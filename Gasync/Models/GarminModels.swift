import Foundation

enum GarminValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported Garmin value")
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value):
            return value
        case .string(let value):
            return Double(value)
        default:
            return nil
        }
    }

    var stringValue: String? {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            return String(value)
        default:
            return nil
        }
    }

    var dateValue: Date? {
        switch self {
        case .string(let value):
            return GarminDateParser.parse(value)
        case .number(let value):
            return GarminDateParser.parse(milliseconds: value)
        default:
            return nil
        }
    }
}

struct GarminDateObject: Decodable, Sendable {
    let date: String?
    let localDate: String?
}

struct GarminChronology: Decodable, Sendable {
    let startTimestampGmt: String?
    let endTimestampGmt: String?
}

struct GarminMovement: Decodable, Sendable {
    let steps: Int?
    let floorsAscended: Int?
    let floorsDescended: Int?
}

struct GarminCalories: Decodable, Sendable {
    let burnedActive: Double?
    let burnedResting: Double?
    let burnedTotal: Double?
}

struct GarminHeartRateSummary: Decodable, Sendable {
    let minValue: Int?
    let maxValue: Int?
    let restingValue: Int?
}

struct GarminHydration: Decodable, Sendable {
    let consumedInFractionalMl: Double?
}

struct GarminRespiration: Decodable, Sendable {
    let avgValue: Double?
    let minValue: Double?
    let maxValue: Double?
    let latestValue: Double?
    let latestTimestampGmt: String?
}

struct GarminPulseOx: Decodable, Sendable {
    let avgValue: Double?
    let minValue: Double?
    let latestValue: Double?
    let latestTimestampGmt: String?
}

struct GarminStress: Decodable, Sendable {
    let avgValue: Double?
    let maxValue: Double?
    let qualifier: String?
}

struct GarminBodyBattery: Decodable, Sendable {
    let minValue: Int?
    let maxValue: Int?
    let latestValue: Int?
    let endOfDayValue: Int?
}

struct GarminDailySummary: Decodable, Sendable {
    let uuid: String?
    let calendarDate: String?
    let wellnessChronology: GarminChronology?
    let movement: GarminMovement?
    let calories: GarminCalories?
    let heartRate: GarminHeartRateSummary?
    let hydration: GarminHydration?
    let respiration: GarminRespiration?
    let pulseOx: GarminPulseOx?
    let stress: GarminStress?
    let bodyBattery: GarminBodyBattery?
}

struct GarminDailySummaryResponse: Decodable, Sendable {
    let data: [GarminDailySummary]?
}

struct GarminSleep: Decodable, Sendable {
    let id: Int64?
    let calendarDate: String?
    let sleepTimeSeconds: Int?
    let napTimeSeconds: Int?
    let sleepStartTimestampGMT: String?
    let sleepEndTimestampGMT: String?
    let deepSleepSeconds: Int?
    let lightSleepSeconds: Int?
    let remSleepSeconds: Int?
    let awakeSleepSeconds: Int?
    let unmeasurableSleepSeconds: Int?
    let averageSpO2Value: Double?
    let averageRespirationValue: Double?
    let avgHeartRate: Double?
}

struct GarminHRVSummary: Decodable, Sendable {
    let calendarDate: String?
    let weeklyAvg: Int?
    let lastNightAvg: Int?
    let lastNight5MinHigh: Int?
    let status: String?
    let createTimeStamp: String?
}

struct GarminHRVReading: Decodable, Sendable {
    let hrvValue: Int?
    let readingTimeGMT: String?
}

struct GarminHRVChart: Decodable, Sendable {
    let startTimestampGMT: String?
    let endTimestampGMT: String?
    let sleepStartTimestampGMT: String?
    let sleepEndTimestampGMT: String?
    let hrvSummary: GarminHRVSummary?
    let hrvReadings: [GarminHRVReading]?
}

struct GarminValueDescriptor: Decodable, Sendable {
    let index: Int?
    let key: String?
}

struct GarminDailyHeartRate: Decodable, Sendable {
    let calendarDate: GarminDateObject?
    let startTimestampGMT: GarminDateObject?
    let endTimestampGMT: GarminDateObject?
    let restingHeartRate: Int?
    let heartRateValueDescriptors: [GarminValueDescriptor]?
    let heartRateValues: [[GarminValue]]?
}

struct GarminSpO2Descriptor: Decodable, Sendable {
    let spo2ValueDescriptorIndex: Int?
    let spo2ValueDescriptorKey: String?
}

struct GarminDailySpO2: Decodable, Sendable {
    let calendarDate: String?
    let startTimestampGMT: String?
    let endTimestampGMT: String?
    let averageSpO2: Double?
    let latestSpO2: Int?
    let latestSpO2TimestampGMT: String?
    let spO2SingleValuesDescriptorList: [GarminSpO2Descriptor]?
    let spO2SingleValues: [[GarminValue]]?
}

struct GarminWeightMeasurement: Decodable, Sendable {
    let calendarDate: String?
    let weight: Double?
    let bmi: Double?
    let bodyFat: Double?
    let timestampGMT: String?
}

struct GarminDailyWeightSummary: Decodable, Sendable {
    let summaryDate: String?
    let allWeightMetrics: [GarminWeightMeasurement]?
}

struct GarminWeightRange: Decodable, Sendable {
    let dailyWeightSummaries: [GarminDailyWeightSummary]?
}

struct GarminActivityType: Decodable, Sendable {
    let typeKey: String?
}

struct GarminActivity: Decodable, Sendable {
    let activityId: Int64?
    let activityUUID: String?
    let activityName: String?
    let startTimeGMT: String?
    let beginTimestamp: Double?
    let duration: Double?
    let elapsedDuration: Double?
    let distance: Double?
    let calories: Double?
    let bmrCalories: Double?
    let averageHR: Double?
    let maxHR: Double?
    let activityType: GarminActivityType?
}

struct GarminSyncData: Sendable {
    var dailySummaries: [GarminDailySummary] = []
    var sleep: [GarminSleep] = []
    var hrv: [GarminHRVChart] = []
    var heartRate: [GarminDailyHeartRate] = []
    var spO2: [GarminDailySpO2] = []
    var weights: [GarminWeightMeasurement] = []
    var activities: [GarminActivity] = []

    init() {}
}
