import Foundation

@MainActor
final class SyncViewModel: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published private(set) var statusMessage = ""
    @Published private(set) var result: SyncResult?
    @Published private(set) var hasAPIKey = false
    @Published private(set) var lastSuccess: Date?
    @Published var selectedDays: Int

    let dependencies: AppDependencies
    let supportsHRV: Bool
    private let defaults: UserDefaults
    private static let daysKey = "Gasync.selectedDays"

    init(dependencies: AppDependencies = AppDependencies(), defaults: UserDefaults = .standard) {
        self.dependencies = dependencies
        self.supportsHRV = HealthKitCapabilities.supportsRMSSD
        self.defaults = defaults
        let storedDays = defaults.integer(forKey: Self.daysKey)
        self.selectedDays = [1, 7, 30, 90].contains(storedDays) ? storedDays : 7
        self.lastSuccess = dependencies.progress.lastSuccess
        if let key = try? dependencies.credentials.read(service: GarminPersonalAPIClient.service, account: GarminPersonalAPIClient.apiKeyAccount), !key.isEmpty {
            self.hasAPIKey = true
            self.statusMessage = "Klar til å synkronisere."
        } else {
            self.hasAPIKey = false
            self.statusMessage = "Legg inn Garmin API-nøkkel i innstillingene."
        }
    }

    func updateDays(_ days: Int) {
        selectedDays = days
        defaults.set(days, forKey: Self.daysKey)
    }

    func sync() async {
        guard !isSyncing else { return }
        guard hasAPIKey else {
            statusMessage = "Legg inn Garmin API-nøkkel i innstillingene."
            return
        }
        isSyncing = true
        statusMessage = "Henter Garmin-data og oppdaterer Apple Helse …"
        dependencies.progress.recordAttempt()
        defer { isSyncing = false }

        do {
            guard try await dependencies.healthStore.requestAuthorization() else {
                throw HealthStoreError.authorizationDenied
            }
            let result = try await dependencies.makeSyncEngine().sync(days: selectedDays)
            self.result = result
            if result.issues.isEmpty {
                dependencies.progress.recordSuccess(result.completedAt)
                statusMessage = "Synkronisering fullført."
            } else {
                statusMessage = "Fullført med \(result.issues.count) advarsler."
            }
            lastSuccess = dependencies.progress.lastSuccess
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func saveAPIKey(_ key: String) async {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "API-nøkkelen kan ikke være tom."
            return
        }
        do {
            try dependencies.credentials.write(trimmed, service: GarminPersonalAPIClient.service, account: GarminPersonalAPIClient.apiKeyAccount)
            await dependencies.client.resetAuthentication()
            hasAPIKey = true
            statusMessage = "API-nøkkelen er lagret i Keychain."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func removeAPIKey() async {
        do {
            await dependencies.client.resetAuthentication()
            try dependencies.credentials.delete(service: GarminPersonalAPIClient.service, account: GarminPersonalAPIClient.apiKeyAccount)
            hasAPIKey = false
            result = nil
            statusMessage = "API-nøkkelen er slettet."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
