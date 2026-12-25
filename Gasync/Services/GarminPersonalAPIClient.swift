import Foundation

struct HTTPResponse: Sendable {
    let statusCode: Int
    let data: Data
    let headers: [String: String]
}

protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

struct URLSessionHTTPClient: HTTPClient {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw GarminAPIError.invalidResponse("Ugyldig HTTP-svar")
        }
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        return HTTPResponse(statusCode: response.statusCode, data: data, headers: headers)
    }
}

enum GarminAPIError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case invalidResponse(String)
    case invalidToken
    case unauthorized
    case rateLimited
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Legg inn en Garmin Personal API-nøkkel i innstillingene."
        case .invalidURL:
            return "Garmin-adressen kunne ikke bygges."
        case .invalidResponse(let message):
            return message
        case .invalidToken:
            return "Garmin returnerte et ugyldig access token."
        case .unauthorized:
            return "Garmin avviste API-nøkkelen eller tokenet."
        case .rateLimited:
            return "Garmin ratebegrenser forespørsler. Vent litt og prøv igjen."
        case .httpStatus(let status):
            return "Garmin returnerte HTTP \(status)."
        }
    }
}

protocol GarminDataClient: Sendable {
    func fetchDailySummaries(startDate: String, endDate: String) async throws -> [GarminDailySummary]
    func fetchSleep(date: String) async throws -> GarminSleep?
    func fetchHRV(date: String) async throws -> GarminHRVChart?
    func fetchHeartRate(date: String) async throws -> GarminDailyHeartRate?
    func fetchSpO2(date: String) async throws -> GarminDailySpO2?
    func fetchWeights(startDate: String, endDate: String) async throws -> [GarminWeightMeasurement]
    func fetchActivities(startDate: String, endDate: String, start: Int, limit: Int) async throws -> [GarminActivity]
    func resetAuthentication() async
}

private struct GarminToken: Codable {
    let value: String
    let expiresAt: Date
}

private struct JWTPayload: Decodable {
    let exp: Double
}

actor GarminPersonalAPIClient: GarminDataClient {
    static let service = "no.fgranlien.Gasync.garmin"
    static let apiKeyAccount = "personal-api-key"
    static let tokenAccount = "access-token"
    private static let tokenPath = "/personalapitoken-service/personal-api/personal-api-key/token"

    private let baseURL: URL
    private let http: any HTTPClient
    private let credentials: any CredentialStore
    private let decoder: JSONDecoder
    private var cachedToken: GarminToken?

    init(baseURL: URL = URL(string: "https://personal.connectapi.garmin.com")!, http: any HTTPClient = URLSessionHTTPClient(), credentials: any CredentialStore = KeychainCredentialStore()) {
        self.baseURL = baseURL
        self.http = http
        self.credentials = credentials
        self.decoder = JSONDecoder()
    }

    func resetAuthentication() async {
        cachedToken = nil
        try? credentials.delete(service: Self.service, account: Self.tokenAccount)
    }

    func fetchDailySummaries(startDate: String, endDate: String) async throws -> [GarminDailySummary] {
        let response: GarminDailySummaryResponse? = try await get(
            "/usersummary-service/v2/dailysummaries",
            query: [URLQueryItem(name: "startDate", value: startDate), URLQueryItem(name: "endDate", value: endDate)]
        )
        return response?.data ?? []
    }

    func fetchSleep(date: String) async throws -> GarminSleep? {
        try await get("/sleep-service/sleep/dailySleep", query: [URLQueryItem(name: "date", value: date)], allowNotFound: true)
    }

    func fetchHRV(date: String) async throws -> GarminHRVChart? {
        try await get("/hrv-service/hrv/\(date)", allowNotFound: true)
    }

    func fetchHeartRate(date: String) async throws -> GarminDailyHeartRate? {
        try await get("/wellness-service/wellness/dailyHeartRate", query: [URLQueryItem(name: "date", value: date)], allowNotFound: true)
    }

    func fetchSpO2(date: String) async throws -> GarminDailySpO2? {
        try await get("/wellness-service/wellness/daily/spo2acclimation/\(date)", allowNotFound: true)
    }

    func fetchWeights(startDate: String, endDate: String) async throws -> [GarminWeightMeasurement] {
        let response: GarminWeightRange? = try await get(
            "/weight-service/weight/range/\(startDate)/\(endDate)",
            query: [URLQueryItem(name: "includeAll", value: "true")],
            allowNotFound: true
        )
        return response?.dailyWeightSummaries?.flatMap { $0.allWeightMetrics ?? [] } ?? []
    }

    func fetchActivities(startDate: String, endDate: String, start: Int, limit: Int) async throws -> [GarminActivity] {
        let response: [GarminActivity]? = try await get(
            "/activitylist-service/activities/search/activities",
            query: [
                URLQueryItem(name: "start", value: String(start)),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "startDate", value: startDate),
                URLQueryItem(name: "endDate", value: endDate)
            ]
        )
        return response ?? []
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], allowNotFound: Bool = false) async throws -> T? {
        var token = try await validToken()
        var response = try await performGET(path, query: query, token: token)
        if response.statusCode == 401 {
            token = try await validToken(forceRefresh: true)
            response = try await performGET(path, query: query, token: token)
        }
        if allowNotFound && (response.statusCode == 404 || response.statusCode == 204) {
            return nil
        }
        try validate(response)
        guard !response.data.isEmpty else { return nil }
        do {
            return try decoder.decode(T.self, from: response.data)
        } catch {
            throw GarminAPIError.invalidResponse("Kunne ikke lese Garmin-svaret for \(path).")
        }
    }

    private func performGET(_ path: String, query: [URLQueryItem], token: GarminToken) async throws -> HTTPResponse {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw GarminAPIError.invalidURL
        }
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            throw GarminAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        return try await http.send(request)
    }

    private func validToken(forceRefresh: Bool = false) async throws -> GarminToken {
        let refreshDate = Date().addingTimeInterval(3600)
        if !forceRefresh, let cachedToken, cachedToken.expiresAt > refreshDate {
            return cachedToken
        }
        if !forceRefresh,
           let stored = try credentials.read(service: Self.service, account: Self.tokenAccount),
           let data = stored.data(using: .utf8),
           let token = try? decoder.decode(GarminToken.self, from: data),
           token.expiresAt > refreshDate {
            cachedToken = token
            return token
        }

        guard let apiKey = try credentials.read(service: Self.service, account: Self.apiKeyAccount),
              !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GarminAPIError.missingAPIKey
        }
        guard let url = URL(string: baseURL.absoluteString + Self.tokenPath) else {
            throw GarminAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("ApiKey \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        let response = try await http.send(request)
        try validate(response)
        guard let value = String(data: response.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            throw GarminAPIError.invalidToken
        }
        let expiresAt = try Self.expiration(of: value)
        let token = GarminToken(value: value, expiresAt: expiresAt)
        let data = try JSONEncoder().encode(token)
        guard let serialized = String(data: data, encoding: .utf8) else {
            throw CredentialStoreError.invalidData
        }
        try credentials.write(serialized, service: Self.service, account: Self.tokenAccount)
        cachedToken = token
        return token
    }

    private func validate(_ response: HTTPResponse) throws {
        guard (200..<300).contains(response.statusCode) else {
            switch response.statusCode {
            case 401: throw GarminAPIError.unauthorized
            case 429: throw GarminAPIError.rateLimited
            default: throw GarminAPIError.httpStatus(response.statusCode)
            }
        }
    }

    private static func expiration(of token: String) throws -> Date {
        let segments = token.split(separator: ".")
        guard segments.count >= 2 else {
            throw GarminAPIError.invalidToken
        }
        var encoded = String(segments[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        guard let data = Data(base64Encoded: encoded),
              let payload = try? JSONDecoder().decode(JWTPayload.self, from: data),
              payload.exp > 0 else {
            throw GarminAPIError.invalidToken
        }
        return Date(timeIntervalSince1970: payload.exp)
    }
}
