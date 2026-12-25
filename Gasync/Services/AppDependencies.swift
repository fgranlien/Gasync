import Foundation

final class SyncProgressStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private static let attemptKey = "Gasync.lastAttempt"
    private static let successKey = "Gasync.lastSuccess"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var lastAttempt: Date? {
        date(for: Self.attemptKey)
    }

    var lastSuccess: Date? {
        date(for: Self.successKey)
    }

    func recordAttempt(_ date: Date = Date()) {
        defaults.set(date, forKey: Self.attemptKey)
    }

    func recordSuccess(_ date: Date = Date()) {
        defaults.set(date, forKey: Self.successKey)
    }

    private func date(for key: String) -> Date? {
        defaults.object(forKey: key) as? Date
    }
}

struct AppDependencies: Sendable {
    let credentials: any CredentialStore
    let client: any GarminDataClient
    let healthStore: any HealthDataStore
    let progress: SyncProgressStore

    init() {
        let credentials = KeychainCredentialStore()
        self.credentials = credentials
        self.client = GarminPersonalAPIClient(credentials: credentials)
        self.healthStore = HealthKitStore()
        self.progress = SyncProgressStore()
    }

    init(credentials: any CredentialStore, client: any GarminDataClient, healthStore: any HealthDataStore, progress: SyncProgressStore) {
        self.credentials = credentials
        self.client = client
        self.healthStore = healthStore
        self.progress = progress
    }

    func makeSyncEngine() -> SyncEngine {
        SyncEngine(client: client, healthStore: healthStore, includeHRV: HealthKitCapabilities.supportsRMSSD)
    }
}
