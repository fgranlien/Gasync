import Foundation

struct HealthDataMapper: Sendable {
    let calendar: Calendar
    let now: Date
    let includeHRV: Bool

    init(calendar: Calendar = .current, now: Date = Date(), includeHRV: Bool = true) {
        self.calendar = calendar
        self.now = now
        self.includeHRV = includeHRV
    }

    func map(_ data: GarminSyncData) -> [HealthSample] {
        var samples: [HealthSample] = []
        let detailedSpO2Days = Set(data.spO2.filter { !($0.spO2SingleValues ?? []).isEmpty }.compactMap(\.calendarDate))

        for summary in data.dailySummaries {
            samples.append(contentsOf: mapDailySummary(summary, detailedSpO2Days: detailedSpO2Days))
        }
        for sleep in data.sleep {
            samples.append(contentsOf: mapSleep(sleep))
        }
        for chart in data.hrv {
            samples.append(contentsOf: mapHRV(chart))
        }
        for heartRate in data.heartRate {
            samples.append(contentsOf: mapHeartRate(heartRate))
        }
        for spO2 in data.spO2 {
            samples.append(contentsOf: mapSpO2(spO2))
        }
        for weight in data.weights {
            samples.append(contentsOf: mapWeight(weight))
        }
        for activity in data.activities {
            if let sample = mapActivity(activity) {
                samples.append(sample)
            }
        }

        var unique: [String: HealthSample] = [:]
        for sample in samples {
            unique[sample.identity] = sample
        }
        return unique.values.sorted {
            if $0.start == $1.start {
                return $0.identity < $1.identity
            }
            return $0.start < $1.start
        }
    }

    private func mapDailySummary(_ summary: GarminDailySummary, detailedSpO2Days: Set<String>) -> [HealthSample] {
        guard let day = GarminDay(summary.calendarDate),
              let dayStart = day.start(ofDay: calendar),
              let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }
        let dayEnd = min(nextDay, now)
        guard dayEnd > dayStart else { return [] }

        var samples: [HealthSample] = []
        let baseMetadata = summary.uuid.map { [HealthMetadataKey.garminUUID: $0] } ?? [:]

        func append(_ kind: HealthQuantityKind, _ value: Double?, _ unit: HealthUnitKind, _ suffix: String, _ metadata: [String: String] = [:], start: Date? = nil, end: Date? = nil) {
            guard let value, value.isFinite else { return }
            let sampleStart = start ?? dayStart
            let sampleEnd = min(end ?? dayEnd, now)
            guard sampleEnd >= sampleStart else { return }
            samples.append(.quantity(HealthQuantitySample(
                kind: kind,
                value: value,
                unit: unit,
                start: sampleStart,
                end: sampleEnd,
                sourceID: "\(day.rawValue):\(suffix)",
                metadata: baseMetadata.merging(metadata) { _, new in new }
            )))
        }

        append(.steps, summary.movement?.steps.map { Double($0) }, .count, "steps")
        append(.activeEnergy, summary.calories?.burnedActive, .kilocalories, "active-energy")
        append(.restingHeartRate, summary.heartRate?.restingValue.map { Double($0) }, .beatsPerMinute, "resting-heart-rate")
        append(.dietaryWater, summary.hydration?.consumedInFractionalMl, .milliliters, "water")

        if let respiration = summary.respiration {
            var metadata: [String: String] = [:]
            if let value = respiration.minValue { metadata["GasyncMinimum"] = String(value) }
            if let value = respiration.maxValue { metadata["GasyncMaximum"] = String(value) }
            if let value = respiration.latestValue { metadata["GasyncLatest"] = String(value) }
            append(.respiratoryRate, respiration.avgValue, .breathsPerMinute, "respiration-average", metadata)
        }

        if !detailedSpO2Days.contains(day.rawValue), let pulseOx = summary.pulseOx {
            var metadata: [String: String] = [:]
            if let value = pulseOx.minValue { metadata["GasyncMinimum"] = String(value) }
            if let value = pulseOx.latestValue { metadata["GasyncLatest"] = String(value) }
            append(.oxygenSaturation, pulseOx.avgValue.map { $0 / 100 }, .percent, "spo2-average", metadata)
        }

        return samples
    }

    private func mapSleep(_ sleep: GarminSleep) -> [HealthSample] {
        guard let start = GarminDateParser.parse(sleep.sleepStartTimestampGMT),
              let end = GarminDateParser.parse(sleep.sleepEndTimestampGMT),
              end > start else {
            return []
        }
        let day = sleep.calendarDate ?? sleep.sleepStartTimestampGMT.map { String($0.prefix(10)) } ?? "unknown"
        let identifier = sleep.id.map { String($0) } ?? day
        var metadata: [String: String] = [:]
        if let value = sleep.deepSleepSeconds { metadata[HealthMetadataKey.deepSleepSeconds] = String(value) }
        if let value = sleep.lightSleepSeconds { metadata[HealthMetadataKey.lightSleepSeconds] = String(value) }
        if let value = sleep.remSleepSeconds { metadata[HealthMetadataKey.remSleepSeconds] = String(value) }
        if let value = sleep.awakeSleepSeconds { metadata[HealthMetadataKey.awakeSleepSeconds] = String(value) }
        if let value = sleep.unmeasurableSleepSeconds { metadata[HealthMetadataKey.unmeasurableSleepSeconds] = String(value) }

        var samples: [HealthSample] = [
            .sleep(HealthSleepSample(stage: .inBed, start: start, end: end, sourceID: "sleep:\(identifier)", metadata: metadata))
        ]

        if let seconds = sleep.sleepTimeSeconds, seconds > 0 {
            let duration = min(TimeInterval(seconds), end.timeIntervalSince(start))
            var sleepMetadata = metadata
            sleepMetadata[HealthMetadataKey.timingPrecision] = "aggregate-end-aligned"
            samples.append(.sleep(HealthSleepSample(
                stage: .asleepUnspecified,
                start: end.addingTimeInterval(-duration),
                end: end,
                sourceID: "sleep:\(identifier)",
                metadata: sleepMetadata
            )))
        }
        return samples
    }

    private func mapHRV(_ chart: GarminHRVChart) -> [HealthSample] {
        guard includeHRV else { return [] }
        let day = chart.hrvSummary?.calendarDate ?? chart.startTimestampGMT.map { String($0.prefix(10)) } ?? "unknown"
        let readings = chart.hrvReadings ?? []
        var samples: [HealthSample] = []

        for reading in readings {
            guard let value = reading.hrvValue,
                  value > 0,
                  let timestamp = GarminDateParser.parse(reading.readingTimeGMT) else {
                continue
            }
            samples.append(.quantity(HealthQuantitySample(
                kind: .hrvRMSSD,
                value: Double(value),
                unit: .milliseconds,
                start: timestamp,
                end: timestamp,
                sourceID: "hrv-reading:\(day):\(timestamp.timeIntervalSince1970)",
                metadata: [HealthMetadataKey.algorithm: "RMSSD"]
            )))
        }

        if samples.isEmpty, let value = chart.hrvSummary?.lastNightAvg, value > 0 {
            let timestamp = GarminDateParser.parse(chart.sleepEndTimestampGMT)
                ?? GarminDateParser.parse(chart.endTimestampGMT)
                ?? GarminDateParser.parse(chart.hrvSummary?.createTimeStamp)
            if let timestamp {
                samples.append(.quantity(HealthQuantitySample(
                    kind: .hrvRMSSD,
                    value: Double(value),
                    unit: .milliseconds,
                    start: timestamp,
                    end: timestamp,
                    sourceID: "hrv-summary:\(day)",
                    metadata: [HealthMetadataKey.algorithm: "RMSSD"]
                )))
            }
        }
        return samples
    }

    private func mapHeartRate(_ heartRate: GarminDailyHeartRate) -> [HealthSample] {
        let day = heartRate.calendarDate?.localDate
            ?? heartRate.calendarDate?.date.map { String($0.prefix(10)) }
            ?? heartRate.startTimestampGMT?.date.map { String($0.prefix(10)) }
            ?? "unknown"
        var samples: [HealthSample] = []

        if let resting = heartRate.restingHeartRate,
           let dayStart = GarminDay(day)?.start(ofDay: calendar) {
            let end = min(calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart, now)
            samples.append(.quantity(HealthQuantitySample(
                kind: .restingHeartRate,
                value: Double(resting),
                unit: .beatsPerMinute,
                start: dayStart,
                end: end,
                sourceID: "\(day):resting-heart-rate"
            )))
        }

        let descriptors = heartRate.heartRateValueDescriptors ?? []
        let timestampIndex = descriptors.first { ($0.key ?? "").lowercased().contains("timestamp") }?.index
        let heartRateIndex = descriptors.first { ($0.key ?? "").lowercased().contains("heartrate") }?.index

        for row in heartRate.heartRateValues ?? [] {
            guard let value = garminValue(at: heartRateIndex, in: row)?.doubleValue,
                  value > 0,
                  let timestamp = garminValue(at: timestampIndex, in: row)?.dateValue else {
                continue
            }
            samples.append(.quantity(HealthQuantitySample(
                kind: .heartRate,
                value: value,
                unit: .beatsPerMinute,
                start: timestamp,
                end: timestamp,
                sourceID: "heart-rate:\(day):\(timestamp.timeIntervalSince1970)"
            )))
        }
        return samples
    }

    private func mapSpO2(_ spO2: GarminDailySpO2) -> [HealthSample] {
        guard let day = spO2.calendarDate else { return [] }
        let descriptors = spO2.spO2SingleValuesDescriptorList ?? []
        let timestampIndex = descriptors.first { ($0.spo2ValueDescriptorKey ?? "").lowercased().contains("timestamp") }?.spo2ValueDescriptorIndex
        let valueIndex = descriptors.first { key in
            let value = (key.spo2ValueDescriptorKey ?? "").lowercased()
            return value.contains("spo2") || value.contains("level")
        }?.spo2ValueDescriptorIndex
        var samples: [HealthSample] = []

        for row in spO2.spO2SingleValues ?? [] {
            guard let value = garminValue(at: valueIndex, in: row)?.doubleValue,
                  value > 0,
                  let timestamp = garminValue(at: timestampIndex, in: row)?.dateValue else {
                continue
            }
            let fraction = value > 1 ? value / 100 : value
            samples.append(.quantity(HealthQuantitySample(
                kind: .oxygenSaturation,
                value: fraction,
                unit: .percent,
                start: timestamp,
                end: timestamp,
                sourceID: "spo2-reading:\(day):\(timestamp.timeIntervalSince1970)"
            )))
        }

        if samples.isEmpty, let average = spO2.averageSpO2,
           let start = GarminDay(day)?.start(ofDay: calendar) {
            let end = min(calendar.date(byAdding: .day, value: 1, to: start) ?? start, now)
            samples.append(.quantity(HealthQuantitySample(
                kind: .oxygenSaturation,
                value: average > 1 ? average / 100 : average,
                unit: .percent,
                start: start,
                end: end,
                sourceID: "\(day):spo2-average"
            )))
        }
        return samples
    }

    private func mapWeight(_ weight: GarminWeightMeasurement) -> [HealthSample] {
        guard let day = GarminDay(weight.calendarDate) else { return [] }
        let timestamp = GarminDateParser.parse(weight.timestampGMT) ?? day.start(ofDay: calendar)
        guard let timestamp else { return [] }
        let sourceID = "weight:\(day.rawValue):\(timestamp.timeIntervalSince1970)"
        var samples: [HealthSample] = []

        if let value = weight.weight, value > 0 {
            samples.append(.quantity(HealthQuantitySample(kind: .bodyMass, value: value * 1000, unit: .grams, start: timestamp, end: timestamp, sourceID: sourceID)))
        }
        if let value = weight.bmi, value > 0 {
            samples.append(.quantity(HealthQuantitySample(kind: .bodyMassIndex, value: value, unit: .count, start: timestamp, end: timestamp, sourceID: sourceID)))
        }
        if let value = weight.bodyFat, value > 0, value <= 100 {
            let fraction = value > 1 ? value / 100 : value
            samples.append(.quantity(HealthQuantitySample(kind: .bodyFatPercentage, value: fraction, unit: .percent, start: timestamp, end: timestamp, sourceID: sourceID)))
        }
        return samples
    }

    private func mapActivity(_ activity: GarminActivity) -> HealthSample? {
        let start = GarminDateParser.parse(milliseconds: activity.beginTimestamp) ?? GarminDateParser.parse(activity.startTimeGMT)
        guard let start,
              let duration = activity.elapsedDuration ?? activity.duration,
              duration > 0 else {
            return nil
        }
        let end = start.addingTimeInterval(duration)
        let identifier = activity.activityUUID ?? activity.activityId.map { String($0) } ?? "\(start.timeIntervalSince1970)"
        let type = activity.activityType?.typeKey ?? "other"
        var metadata: [String: String] = [
            HealthMetadataKey.garminActivityType: type
        ]
        if let name = activity.activityName { metadata[HealthMetadataKey.garminActivityName] = name }
        if let value = activity.averageHR { metadata[HealthMetadataKey.averageHeartRate] = String(value) }
        if let value = activity.maxHR { metadata[HealthMetadataKey.maximumHeartRate] = String(value) }
        if let value = activity.calories { metadata[HealthMetadataKey.totalCalories] = String(value) }
        if let value = activity.bmrCalories { metadata[HealthMetadataKey.bmrCalories] = String(value) }
        if let total = activity.calories, let bmr = activity.bmrCalories {
            metadata[HealthMetadataKey.activeCalories] = String(max(total - bmr, 0))
        }

        return .workout(HealthWorkoutSample(
            kind: workoutKind(for: type),
            start: start,
            end: end,
            sourceID: "activity:\(identifier)",
            totalEnergyKilocalories: nil,
            totalDistanceMeters: activity.distance,
            metadata: metadata
        ))
    }

    private func workoutKind(for type: String) -> HealthWorkoutKind {
        let value = type.lowercased()
        if value.contains("running") || value.contains("trail") { return .running }
        if value.contains("cycling") || value.contains("biking") { return .cycling }
        if value.contains("swimming") { return .swimming }
        if value.contains("hiking") { return .hiking }
        if value.contains("walking") { return .walking }
        if value.contains("strength") { return .strength }
        if value.contains("yoga") { return .yoga }
        return .other
    }

    private func garminValue(at index: Int?, in row: [GarminValue]) -> GarminValue? {
        guard let index, index >= 0, index < row.count else { return nil }
        return row[index]
    }
}
