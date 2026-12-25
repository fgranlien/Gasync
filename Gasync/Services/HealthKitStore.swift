import Foundation
import HealthKit

protocol HealthDataStore: Sendable {
    func requestAuthorization() async throws -> Bool
    func save(_ samples: [HealthSample]) async throws -> HealthSaveResult
}

enum HealthStoreError: LocalizedError {
    case healthDataUnavailable
    case authorizationDenied
    case invalidSample(String)
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .healthDataUnavailable:
            return "Apple Helse er ikke tilgjengelig på denne enheten."
        case .authorizationDenied:
            return "Gasync fikk ikke tilgang til Apple Helse."
        case .invalidSample(let message):
            return message
        case .operationFailed(let message):
            return message
        }
    }
}

actor HealthKitStore: HealthDataStore {
    private let store: HKHealthStore

    init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    func requestAuthorization() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthStoreError.healthDataUnavailable
        }
        let types = Self.allTypes
        return try await withCheckedThrowingContinuation { continuation in
            store.requestAuthorization(toShare: types, read: types) { success, error in
                if let error {
                    continuation.resume(throwing: HealthStoreError.operationFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: success)
                }
            }
        }
    }

    func save(_ samples: [HealthSample]) async throws -> HealthSaveResult {
        guard !samples.isEmpty else {
            return HealthSaveResult(inserted: 0, updated: 0, unchanged: 0)
        }
        let existing = try await existingSamples(for: samples)
        var existingByIdentity: [String: HKSample] = [:]
        var obsolete: [HKSample] = []
        for sample in existing {
            guard let identity = identity(of: sample) else { continue }
            if existingByIdentity[identity] == nil {
                existingByIdentity[identity] = sample
            } else {
                obsolete.append(sample)
            }
        }

        var toSave: [HKSample] = []
        var inserted = 0
        var updated = 0
        var unchanged = 0
        for sample in samples {
            let object = try makeHKSample(from: sample)
            if let current = existingByIdentity[sample.identity] {
                if current.metadata?[HealthMetadataKey.fingerprint] as? String == sample.fingerprint {
                    unchanged += 1
                } else {
                    obsolete.append(current)
                    toSave.append(object)
                    updated += 1
                }
            } else {
                toSave.append(object)
                inserted += 1
            }
        }

        if !obsolete.isEmpty {
            try await delete(objects: obsolete)
        }
        if !toSave.isEmpty {
            try await save(objects: toSave)
        }
        return HealthSaveResult(inserted: inserted, updated: updated, unchanged: unchanged)
    }

    private func existingSamples(for samples: [HealthSample]) async throws -> [HKSample] {
        guard let start = samples.map(\.start).min(), let end = samples.map(\.end).max() else {
            return []
        }
        let types = Set(samples.map { sampleType(for: $0) })
        var result: [HKSample] = []
        for type in types {
            let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                HKQuery.predicateForObjects(from: HKSource.default())
            ])
            result.append(contentsOf: try await query(type: type, predicate: predicate))
        }
        return result
    }

    private func query(type: HKSampleType, predicate: NSPredicate) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error {
                    continuation.resume(throwing: HealthStoreError.operationFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            store.execute(query)
        }
    }

    private func save(objects: [HKSample]) async throws {
        try await withCheckedThrowingContinuation<Void, Error> { continuation in
            store.save(objects) { success, error in
                if let error {
                    continuation.resume(throwing: HealthStoreError.operationFailed(error.localizedDescription))
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: HealthStoreError.operationFailed("Kunne ikke skrive til Apple Helse."))
                }
            }
        }
    }

    private func delete(objects: [HKSample]) async throws {
        try await withCheckedThrowingContinuation<Void, Error> { continuation in
            store.delete(objects) { success, error in
                if let error {
                    continuation.resume(throwing: HealthStoreError.operationFailed(error.localizedDescription))
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: HealthStoreError.operationFailed("Kunne ikke oppdatere eldre Gasync-prøver."))
                }
            }
        }
    }

    private func makeHKSample(from sample: HealthSample) throws -> HKSample {
        var metadata = sample.metadata
        metadata[HealthMetadataKey.sourceID] = sample.sourceID
        metadata[HealthMetadataKey.fingerprint] = sample.fingerprint
        metadata[HealthMetadataKey.source] = "Garmin"
        let plistMetadata = metadata.mapValues { $0 as Any }

        switch sample {
        case .quantity(let sample):
            guard let type = quantityType(for: sample.kind) else {
                throw HealthStoreError.invalidSample("Mangler HealthKit-type for \(sample.kind.rawValue).")
            }
            let unit = hkUnit(for: sample.unit)
            let quantity = HKQuantity(unit: unit, doubleValue: sample.value)
            return HKQuantitySample(type: type, quantity: quantity, start: sample.start, end: sample.end, metadata: plistMetadata)
        case .sleep(let sample):
            let value: HKCategoryValueSleepAnalysis
            switch sample.stage {
            case .inBed: value = .inBed
            case .asleepUnspecified: value = .asleepUnspecified
            }
            var sleepMetadata = plistMetadata
            sleepMetadata[HKMetadataKeyTimeZone] = TimeZone.current.identifier
            return HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: value.rawValue, start: sample.start, end: sample.end, metadata: sleepMetadata)
        case .workout(let sample):
            let energy = sample.totalEnergyKilocalories.map { HKQuantity(unit: .kilocalorie(), doubleValue: $0) }
            let distance = sample.totalDistanceMeters.map { HKQuantity(unit: .meter(), doubleValue: $0) }
            return HKWorkout(
                activityType: workoutType(for: sample.kind),
                start: sample.start,
                end: sample.end,
                workoutEvents: nil,
                totalEnergyBurned: energy,
                totalDistance: distance,
                metadata: plistMetadata
            )
        }
    }

    private func identity(of sample: HKSample) -> String? {
        guard let sourceID = sample.metadata?[HealthMetadataKey.sourceID] as? String else {
            return nil
        }
        if let sample = sample as? HKQuantitySample, let kind = quantityKind(for: sample.quantityType) {
            return "quantity:\(kind.rawValue):\(sourceID)"
        }
        if let sample = sample as? HKCategorySample,
           let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) {
            let stage: HealthSleepStage?
            switch value {
            case .inBed: stage = .inBed
            case .asleepUnspecified: stage = .asleepUnspecified
            default: stage = nil
            }
            if let stage {
                return "sleep:\(stage.rawValue):\(sourceID)"
            }
        }
        if sample is HKWorkout {
            return "workout:\(sourceID)"
        }
        return nil
    }

    private func sampleType(for sample: HealthSample) -> HKSampleType {
        switch sample {
        case .quantity(let sample):
            return quantityType(for: sample.kind) ?? HKQuantityType(.stepCount)
        case .sleep:
            return HKCategoryType(.sleepAnalysis)
        case .workout:
            return HKWorkoutType.workoutType()
        }
    }

    private func quantityType(for kind: HealthQuantityKind) -> HKQuantityType? {
        let identifier: HKQuantityTypeIdentifier
        switch kind {
        case .steps: identifier = .stepCount
        case .activeEnergy: identifier = .activeEnergyBurned
        case .restingHeartRate: identifier = .restingHeartRate
        case .heartRate: identifier = .heartRate
        case .hrvRMSSD: identifier = .heartRateVariabilityRMSSD
        case .oxygenSaturation: identifier = .oxygenSaturation
        case .respiratoryRate: identifier = .respiratoryRate
        case .bodyMass: identifier = .bodyMass
        case .bodyMassIndex: identifier = .bodyMassIndex
        case .bodyFatPercentage: identifier = .bodyFatPercentage
        case .dietaryWater: identifier = .dietaryWater
        }
        return HKQuantityType.quantityType(forIdentifier: identifier)
    }

    private func quantityKind(for type: HKQuantityType) -> HealthQuantityKind? {
        let kinds: [HealthQuantityKind] = [.steps, .activeEnergy, .restingHeartRate, .heartRate, .hrvRMSSD, .oxygenSaturation, .respiratoryRate, .bodyMass, .bodyMassIndex, .bodyFatPercentage, .dietaryWater]
        return kinds.first { quantityType(for: $0) == type }
    }

    private func hkUnit(for unit: HealthUnitKind) -> HKUnit {
        switch unit {
        case .count: return .count()
        case .kilocalories: return .kilocalorie()
        case .beatsPerMinute, .breathsPerMinute: return HKUnit.count().unitDivided(by: .minute())
        case .milliseconds: return .secondUnit(with: .milli)
        case .percent: return .percent()
        case .grams: return .gram()
        case .milliliters: return .literUnit(with: .milli)
        }
    }

    private func workoutType(for kind: HealthWorkoutKind) -> HKWorkoutActivityType {
        switch kind {
        case .running: return .running
        case .cycling: return .cycling
        case .swimming: return .swimming
        case .walking: return .walking
        case .hiking: return .hiking
        case .strength: return .traditionalStrengthTraining
        case .yoga: return .yoga
        case .other: return .other
        }
    }

    private static var allTypes: Set<HKSampleType> {
        let identifiers: [HKQuantityTypeIdentifier] = [
            .stepCount,
            .activeEnergyBurned,
            .restingHeartRate,
            .heartRate,
            .heartRateVariabilityRMSSD,
            .oxygenSaturation,
            .respiratoryRate,
            .bodyMass,
            .bodyMassIndex,
            .bodyFatPercentage,
            .dietaryWater
        ]
        var types: Set<HKSampleType> = [HKCategoryType(.sleepAnalysis), HKWorkoutType.workoutType()]
        for identifier in identifiers {
            if let type = HKQuantityType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }
        return types
    }
}
