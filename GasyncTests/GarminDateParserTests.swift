import XCTest
@testable import Gasync

final class GarminDateParserTests: XCTestCase {
    func testParsesGMTTimestampWithoutOffsetAsUTC() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let expected = calendar.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 9, minute: 47, second: 59))?.addingTimeInterval(0.031)
        let actual = GarminDateParser.parse("2026-08-10T09:47:59.031")
        XCTAssertEqual(actual?.timeIntervalSince1970 ?? 0, expected?.timeIntervalSince1970 ?? -1, accuracy: 0.001)
    }

    func testParsesActivityTimestamp() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let expected = calendar.date(from: DateComponents(year: 2026, month: 8, day: 31, hour: 22, minute: 1, second: 18))
        XCTAssertEqual(GarminDateParser.parse("2026-08-31 22:01:18"), expected)
    }

    func testParsesMilliseconds() {
        XCTAssertEqual(GarminDateParser.parse(milliseconds: 1500), Date(timeIntervalSince1970: 1.5))
    }

    func testGarminDayUsesCalendarTimeZone() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        let day = try XCTUnwrap(GarminDay("2026-08-30"))
        let start = try XCTUnwrap(day.start(ofDay: calendar))
        let components = calendar.dateComponents([.year, .month, .day, .hour], from: start)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 8)
        XCTAssertEqual(components.day, 30)
        XCTAssertEqual(components.hour, 0)
        XCTAssertNil(GarminDay("30.08.2026"))
    }
}
