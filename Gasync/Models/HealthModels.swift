import Foundation

enum HealthQuantityKind: String, Hashable, Sendable {
    case steps
    case activeEnergy
    case restingHeartRate
    case heartRate
    case hrvRMSSD
    case oxygenSaturation
    case respiratoryRate
    case bodyMass
    case bodyMassIndex
    case bodyFatPercentage
    case dietaryWater
}

enum HealthUnitKind: String, Hashable, Sendable {
    case count
    case kilocalories
    case beatsPerMinute
    case milliseconds
    case percent
    case breathsPerMinute
    case grams
    case milliliters
}

enum HealthSleepStage: String, Hashable, Sendable {
    case inBed
    case asleepUnspecified
}

enum HealthWorkoutKind: String, Hashable, Sendable {
    case running
    case cycling
    case swimming
    case walking
    case hiking
    case strength
    case yoga
    case other
}

struct HealthQuantitySample: Sendable {
    let kind: HealthQuantityKind
    let value: Double
    let unit: HealthUnitKind
    let start: Date
    let end: Date
    let sourceID: String
    let metadata: [String: String]

    init(kind: HealthQuantityKind, value: Double, unit: HealthUnitKind, start: Date, end: Date, sourceID: String, metadata: [String: String] = [:]) {
        self.kind = kind
        self.value = value
        self.unit = unit
        self.start = start
        self.end = end
        self.sourceID = sourceID
        self.metadata = metadata
    }
}

struct HealthSleepSample: Sendable {
    let stage: HealthSleepStage
    let start: Date
    let end: Date
    let sourceID: String
    let metadata: [String: String]
}

struct HealthWorkoutSample: Sendable {
    let kind: HealthWorkoutKind
    let start: Date
    let end: Date
    let sourceID: String
    let totalEnergyKilocalories: Double?
    let totalDistanceMeters: Double?
    let metadata: [String: String]
}

enum HealthSample: Sendable {
    case quantity(HealthQuantitySample)
    case sleep(HealthSleepSample)
    case workout(HealthWorkoutSample)

    var sourceID: String {
        switch self {
        case .quantity(let sample): return sample.sourceID
        case .sleep(let sample): return sample.sourceID
        case .workout(let sample): return sample.sourceID
        }
    }

    var identity: String {
        switch self {
        case .quantity(let sample):
            return "quantity:\(sample.kind.rawValue):\(sample.sourceID)"
        case .sleep(let sample):
            return "sleep:\(sample.stage.rawValue):\(sample.sourceID)"
        case .workout(let sample):
            return "workout:\(sample.sourceID)"
        }
    }

    var start: Date {
        switch self {
        case .quantity(let sample): return sample.start
        case .sleep(let sample): return sample.start
        case .workout(let sample): return sample.start
        }
    }

    var end: Date {
        switch self {
        case .quantity(let sample): return sample.end
        case .sleep(let sample): return sample.end
        case .workout(let sample): return sample.end
        }
    }

    var metadata: [String: String] {
        switch self {
        case .quantity(let sample): return sample.metadata
        case .sleep(let sample): return sample.metadata
        case .workout(let sample): return sample.metadata
        }
    }

    var fingerprint: String {
        let metadataString = metadata.keys.sorted().map { key in "\(key)=\(metadata[key] ?? "")" }.joined(separator: ";")
        switch self {
        case .quantity(let sample):
            return "q|\(sample.kind.rawValue)|\(sample.value)|\(sample.unit.rawValue)|\(sample.start.timeIntervalSince1970)|\(sample.end.timeIntervalSince1970)|\(metadataString)"
        case .sleep(let sample):
            return "s|\(sample.stage.rawValue)|\(sample.start.timeIntervalSince1970)|\(sample.end.timeIntervalSince1970)|\(metadataString)"
        case .workout(let sample):
            return "w|\(sample.kind.rawValue)|\(sample.start.timeIntervalSince1970)|\(sample.end.timeIntervalSince1970)|\(sample.totalEnergyKilocalories ?? -1)|\(sample.totalDistanceMeters ?? -1)|\(metadataString)"
        }
    }
}

struct HealthSaveResult: Sendable, Equatable {
    let inserted: Int
    let updated: Int
    let unchanged: Int
}

struct SyncIssue: Hashable, Sendable {
    let metric: String
    let date: String?
    let message: String
}

struct SyncResult: Sendable, Equatable {
    let fetchedSampleCount: Int
    let saveResult: HealthSaveResult
    let issues: [SyncIssue]
    let completedAt: Date
}
