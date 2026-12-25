import XCTest
@testable import Gasync

final class GarminPersonalAPIClientTests: XCTestCase {
    func testExchangesAPIKeyAndUsesBearerToken() async throws {
        let credentials = MockCredentialStore()
        credentials.values[GarminPersonalAPIClient.apiKeyAccount] = "test-key"
        let http = MockHTTPClient()
        let token = makeToken(expiresAt: Date().addingTimeInterval(7200))
        await http.enqueue(HTTPResponse(statusCode: 200, data: Data(token.utf8), headers: [:]))
        await http.enqueue(HTTPResponse(statusCode: 200, data: Data(#"{"data":[]}"#.utf8), headers: [:]))
        let client = GarminPersonalAPIClient(baseURL: URL(string: "https://example.com")!, http: http, credentials: credentials)

        let result = try await client.fetchDailySummaries(startDate: "2026-08-01", endDate: "2026-08-07")

        XCTAssertTrue(result.isEmpty)
        let requests = await http.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].httpMethod, "POST")
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Authorization"), "ApiKey test-key")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer \(token)")
    }

    func testRefreshesTokenOnceAfterUnauthorized() async throws {
        let credentials = MockCredentialStore()
        credentials.values[GarminPersonalAPIClient.apiKeyAccount] = "test-key"
        let http = MockHTTPClient()
        let firstToken = makeToken(expiresAt: Date().addingTimeInterval(7200))
        let secondToken = makeToken(expiresAt: Date().addingTimeInterval(10800))
        await http.enqueue(HTTPResponse(statusCode: 200, data: Data(firstToken.utf8), headers: [:]))
        await http.enqueue(HTTPResponse(statusCode: 401, data: Data(), headers: [:]))
        await http.enqueue(HTTPResponse(statusCode: 200, data: Data(secondToken.utf8), headers: [:]))
        await http.enqueue(HTTPResponse(statusCode: 200, data: Data(#"{"data":[]}"#.utf8), headers: [:]))
        let client = GarminPersonalAPIClient(baseURL: URL(string: "https://example.com")!, http: http, credentials: credentials)

        _ = try await client.fetchDailySummaries(startDate: "2026-08-01", endDate: "2026-08-07")

        let requests = await http.requests
        XCTAssertEqual(requests.count, 4)
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer \(secondToken)")
    }

    func testMissingAPIKeyFailsBeforeHTTP() async {
        let http = MockHTTPClient()
        let client = GarminPersonalAPIClient(baseURL: URL(string: "https://example.com")!, http: http, credentials: MockCredentialStore())

        do {
            _ = try await client.fetchDailySummaries(startDate: "2026-08-01", endDate: "2026-08-07")
            XCTFail("Expected missing API key error")
        } catch let error as GarminAPIError {
            guard case .missingAPIKey = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        let requests = await http.requests
        XCTAssertTrue(requests.isEmpty)
    }

    private func makeToken(expiresAt: Date) -> String {
        let header = Data(#"{"alg":"none"}"#.utf8).base64URLEncoded
        let payload = Data("{\"exp\":\(expiresAt.timeIntervalSince1970)}".utf8).base64URLEncoded
        return "\(header).\(payload).signature"
    }
}

private extension Data {
    var base64URLEncoded: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

final class MockCredentialStore: CredentialStore, @unchecked Sendable {
    var values: [String: String] = [:]
    private let lock = NSLock()

    func read(service: String, account: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return values[account]
    }

    func write(_ value: String, service: String, account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        values[account] = value
    }

    func delete(service: String, account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        values.removeValue(forKey: account)
    }
}

actor MockHTTPClient: HTTPClient {
    private var responses: [HTTPResponse] = []
    private(set) var requests: [URLRequest] = []

    func enqueue(_ response: HTTPResponse) {
        responses.append(response)
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !responses.isEmpty else {
            throw GarminAPIError.invalidResponse("No mock response")
        }
        return responses.removeFirst()
    }
}
