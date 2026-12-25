import XCTest
@testable import Gasync

final class SyncEngineTests: XCTestCase {
    func testSplitsDailySummariesIntoSevenDayChunks() async throws {
        let client = MockGarminDataClient()
        let healthStore = MockHealthDataStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = GarminDateParser.parse("2026-08-31T12:00:00")!
        let engine = SyncEngine(client: client, healthStore: healthStore, calendar: calendar, now: { now })

        let result = try await engine.sync(days: 8)

        let ranges = await client.dailyRanges
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual(ranges.first?.0, "2026-08-24")
        XCTAssertEqual(ranges.first?.1, "2026-08-30")
        XCTAssertEqual(ranges.last?.0, "2026-08-31")
        XCTAssertEqual(ranges.last?.1, "2026-08-31")
        XCTAssertEqual(result.issues, [])
        let saved = await healthStore.savedSamples
        XCTAssertTrue(saved.isEmpty)
    }

    func testSkipsHRVRequestsWhenRMSSDIsUnsupported() async throws {
        let client = MockGarminDataClient()
        let healthStore = MockHealthDataStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = GarminDateParser.parse("2026-08-31T12:00:00")!
        let engine = SyncEngine(client: client, healthStore: healthStore, includeHRV: false, calendar: calendar, now: { now })

        _ = try await engine.sync(days: 1)

        let requestCount = await client.hrvRequests
        XCTAssertEqual(requestCount, 0)
    }
}

actor MockGarminDataClient: GarminDataClient {
    private(set) var dailyRanges: [(String, String)] = []
    private(set) var hrvRequests = 0

    func fetchDailySummaries(startDate: String, endDate: String) async throws -> [GarminDailySummary] {
        dailyRanges.append((startDate, endDate))
        return []
    }

    func fetchSleep(date: String) async throws -> GarminSleep? { nil }
    func fetchHRV(date: String) async throws -> GarminHRVChart? {
        hrvRequests += 1
        return nil
    }
    func fetchHeartRate(date: String) async throws -> GarminDailyHeartRate? { nil }
    func fetchSpO2(date: String) async throws -> GarminDailySpO2? { nil }
    func fetchWeights(startDate: String, endDate: String) async throws -> [GarminWeightMeasurement] { [] }
    func fetchActivities(startDate: String, endDate: String, start: Int, limit: Int) async throws -> [GarminActivity] { [] }
    func resetAuthentication() async {}
}

actor MockHealthDataStore: HealthDataStore {
    private(set) var savedSamples: [HealthSample] = []

    func requestAuthorization() async throws -> Bool { true }

    func save(_ samples: [HealthSample]) async throws -> HealthSaveResult {
        savedSamples.append(contentsOf: samples)
        return HealthSaveResult(inserted: samples.count, updated: 0, unchanged: 0)
    }
}
