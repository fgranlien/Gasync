import XCTest
@testable import Gasync

final class HealthDataMapperTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private var now: Date {
        GarminDateParser.parse("2026-08-31T12:00:00")!
    }

    func testMapsDailySummaryQuantities() throws {
        let response: GarminDailySummaryResponse = try decode(#"{"data":[{"uuid":"abc","calendarDate":"2026-08-30","movement":{"steps":1234},"calories":{"burnedActive":456.7},"heartRate":{"restingValue":52},"hydration":{"consumedInFractionalMl":750.5},"respiration":{"avgValue":14},"pulseOx":{"avgValue":96}}]}"#)
        var data = GarminSyncData()
        data.dailySummaries = response.data ?? []

        let samples = HealthDataMapper(calendar: calendar, now: now).map(data)

        XCTAssertEqual(quantity(.steps, in: samples)?.value, 1234)
        XCTAssertEqual(quantity(.activeEnergy, in: samples)?.value, 456.7)
        XCTAssertEqual(quantity(.restingHeartRate, in: samples)?.value, 52)
        XCTAssertEqual(quantity(.dietaryWater, in: samples)?.value, 750.5)
        XCTAssertEqual(quantity(.respiratoryRate, in: samples)?.value, 14)
        XCTAssertEqual(quantity(.oxygenSaturation, in: samples)?.value, 0.96)
    }

    func testMapsHRVAsRMSSD() throws {
        let chart: GarminHRVChart = try decode(#"{"startTimestampGMT":"2026-08-30T22:00:00.000","endTimestampGMT":"2026-08-31T06:00:00.000","hrvSummary":{"calendarDate":"2026-08-30","lastNightAvg":44},"hrvReadings":[{"hrvValue":42,"readingTimeGMT":"2026-08-30T23:00:00.000"},{"hrvValue":45,"readingTimeGMT":"2026-08-30T23:05:00.000"}]}"#)
        var data = GarminSyncData()
        data.hrv = [chart]

        let samples = HealthDataMapper(calendar: calendar, now: now).map(data)

        XCTAssertEqual(samples.count, 2)
        XCTAssertTrue(samples.allSatisfy { sample in
            if case .quantity(let quantity) = sample {
                return quantity.kind == .hrvRMSSD && quantity.unit == .milliseconds && quantity.metadata[HealthMetadataKey.algorithm] == "RMSSD"
            }
            return false
        })
    }

    func testSkipsHRVWhenRMSSDIsUnsupported() throws {
        let chart: GarminHRVChart = try decode(#"{"startTimestampGMT":"2026-08-30T22:00:00.000","endTimestampGMT":"2026-08-31T06:00:00.000","hrvSummary":{"calendarDate":"2026-08-30","lastNightAvg":44}}"#)
        var data = GarminSyncData()
        data.hrv = [chart]

        let samples = HealthDataMapper(calendar: calendar, now: now, includeHRV: false).map(data)

        XCTAssertTrue(samples.isEmpty)
    }

    func testMapsSleepWithoutInventingStageTimestamps() throws {
        let sleep: GarminSleep = try decode(#"{"id":99,"calendarDate":"2026-08-30","sleepTimeSeconds":25200,"sleepStartTimestampGMT":"2026-08-30T22:00:00.000","sleepEndTimestampGMT":"2026-08-31T06:00:00.000","deepSleepSeconds":5400,"lightSleepSeconds":14400,"remSleepSeconds":5400,"awakeSleepSeconds":3600}"#)
        var data = GarminSyncData()
        data.sleep = [sleep]

        let samples = HealthDataMapper(calendar: calendar, now: now).map(data)
        let inBed = try XCTUnwrap(sleepSample(.inBed, in: samples))
        let asleep = try XCTUnwrap(sleepSample(.asleepUnspecified, in: samples))

        XCTAssertEqual(inBed.end.timeIntervalSince(inBed.start), 28800, accuracy: 0.001)
        XCTAssertEqual(asleep.end.timeIntervalSince(asleep.start), 25200, accuracy: 0.001)
        XCTAssertEqual(asleep.end, inBed.end)
        XCTAssertEqual(asleep.metadata[HealthMetadataKey.deepSleepSeconds], "5400")
        XCTAssertEqual(asleep.metadata[HealthMetadataKey.timingPrecision], "aggregate-end-aligned")
    }

    func testMapsDynamicHeartRateRowsAndDeduplicatesRestingHeartRate() throws {
        let heartRate: GarminDailyHeartRate = try decode(#"{"calendarDate":{"localDate":"2026-08-30"},"restingHeartRate":50,"heartRateValueDescriptors":[{"index":0,"key":"timestamp"},{"index":1,"key":"heartrate"}],"heartRateValues":[["2026-08-30T10:15:00.000",72]]}"#)
        let summary: GarminDailySummary = try decode(#"{"calendarDate":"2026-08-30","heartRate":{"restingValue":55}}"#)
        var data = GarminSyncData()
        data.dailySummaries = [summary]
        data.heartRate = [heartRate]

        let samples = HealthDataMapper(calendar: calendar, now: now).map(data)
        let resting = try XCTUnwrap(quantity(.restingHeartRate, in: samples))
        let pulse = try XCTUnwrap(quantity(.heartRate, in: samples))

        XCTAssertEqual(resting.value, 50)
        XCTAssertEqual(pulse.value, 72)
        XCTAssertEqual(samples.filter { $0.identity.contains("resting-heart-rate") }.count, 1)
    }

    func testMapsActivityToWorkout() throws {
        let activity: GarminActivity = try decode(#"{"activityId":123,"activityName":"Morning run","beginTimestamp":1000,"elapsedDuration":60,"distance":1000,"calories":100,"bmrCalories":20,"averageHR":140,"activityType":{"typeKey":"running"}}"#)
        var data = GarminSyncData()
        data.activities = [activity]

        let sample = try XCTUnwrap(HealthDataMapper(calendar: calendar, now: now).map(data).first)
        guard case .workout(let workout) = sample else {
            return XCTFail("Expected workout")
        }
        XCTAssertEqual(workout.kind, .running)
        XCTAssertEqual(workout.end.timeIntervalSince(workout.start), 60, accuracy: 0.001)
        XCTAssertEqual(workout.totalDistanceMeters, 1000)
        XCTAssertNil(workout.totalEnergyKilocalories)
        XCTAssertEqual(workout.metadata[HealthMetadataKey.totalCalories], "100.0")
        XCTAssertEqual(workout.metadata[HealthMetadataKey.activeCalories], "80.0")
        XCTAssertEqual(workout.metadata[HealthMetadataKey.averageHeartRate], "140.0")
    }

    private func quantity(_ kind: HealthQuantityKind, in samples: [HealthSample]) -> HealthQuantitySample? {
        samples.compactMap { sample in
            if case .quantity(let quantity) = sample, quantity.kind == kind {
                return quantity
            }
            return nil
        }.first
    }

    private func sleepSample(_ stage: HealthSleepStage, in samples: [HealthSample]) -> HealthSleepSample? {
        samples.compactMap { sample in
            if case .sleep(let sleep) = sample, sleep.stage == stage {
                return sleep
            }
            return nil
        }.first
    }

    private func decode<T: Decodable>(_ string: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(string.utf8))
    }
}
