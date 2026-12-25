import Foundation

enum HealthMetadataKey {
    static let sourceID = "GasyncSourceID"
    static let fingerprint = "GasyncFingerprint"
    static let source = "GasyncSource"
    static let algorithm = "GasyncAlgorithm"
    static let timingPrecision = "GasyncTimingPrecision"
    static let garminUUID = "GasyncGarminUUID"
    static let deepSleepSeconds = "GasyncDeepSleepSeconds"
    static let lightSleepSeconds = "GasyncLightSleepSeconds"
    static let remSleepSeconds = "GasyncREMSeconds"
    static let awakeSleepSeconds = "GasyncAwakeSeconds"
    static let unmeasurableSleepSeconds = "GasyncUnmeasurableSleepSeconds"
    static let averageHeartRate = "GasyncAverageHeartRate"
    static let maximumHeartRate = "GasyncMaximumHeartRate"
    static let garminActivityType = "GasyncGarminActivityType"
    static let garminActivityName = "GasyncGarminActivityName"
    static let totalCalories = "GasyncTotalCalories"
    static let bmrCalories = "GasyncBMRCalories"
    static let activeCalories = "GasyncActiveCalories"
}
