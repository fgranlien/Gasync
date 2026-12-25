import Foundation

struct GarminDay: Sendable, Hashable {
    let rawValue: String

    init?(_ rawValue: String?) {
        guard let rawValue, rawValue.count == 10 else { return nil }
        let components = rawValue.split(separator: "-", omittingEmptySubsequences: false)
        guard components.count == 3, components.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
        self.rawValue = rawValue
    }

    func start(ofDay calendar: Calendar) -> Date? {
        let values = rawValue.split(separator: "-").compactMap { Int($0) }
        guard values.count == 3 else { return nil }
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = values[0]
        components.month = values[1]
        components.day = values[2]
        return calendar.date(from: components)
    }
}

enum GarminDateParser {
    static func parse(_ value: String?, timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!) -> Date? {
        guard let value, !value.isEmpty else { return nil }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = timeZone
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFormatter.date(from: value) {
            return date
        }
        isoFormatter.formatOptions = [.withInternetDateTime]
        if let date = isoFormatter.date(from: value) {
            return date
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return date
            }
        }
        return nil
    }

    static func parse(milliseconds: Double?) -> Date? {
        guard let milliseconds else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }

    static func parseAny(_ value: GarminValue) -> Date? {
        value.dateValue
    }
}
