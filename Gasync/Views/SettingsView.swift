import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: SyncViewModel
    @State private var apiKey = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Garmin Personal API") {
                    SecureField("Lim inn API-nøkkel", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Lagre nøkkel") {
                        Task {
                            await viewModel.saveAPIKey(apiKey)
                            apiKey = ""
                        }
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if viewModel.hasAPIKey {
                        LabeledContent("Status", value: "Nøkkel lagret")
                        Button("Slett nøkkel", role: .destructive) {
                            Task { await viewModel.removeAPIKey() }
                        }
                    }
                    Link("Opprett nøkkel i Garmin Connect", destination: URL(string: "https://connect.garmin.com/app/settings/personalApiToken")!)
                    Link("Garmin Personal API-dokumentasjon", destination: URL(string: "https://developer.garmin.com/gc-developer-program/personal/personal-api")!)
                }

                Section("Datakvalitet") {
                    if viewModel.supportsHRV {
                        Text("HRV eksporteres som RMSSD til HealthKit på iOS 27. Ikke bland disse verdiene med SDNN.")
                    } else {
                        Text("HRV kan ikke eksporteres på denne iOS-versjonen fordi Apple Helse mangler RMSSD-typen. Andre kompatible data synkroniseres som normalt.")
                    }
                    Text("Garmins søvnsammendrag har stage-totaler uten tidsstempler. Gasync bevarer total søvntid som uspesifisert søvn og lagrer stage-totalene som metadata, ikke som fabrikkerte stadier.")
                    Text("Body Battery, stress og andre Garmin-score uten presis HealthKit-type vises ikke som egne Apple Helse-målinger.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Section("Personvern") {
                    Text("API-nøkkel og access token lagres i Keychain. Helse-data sendes ikke til en Gasync-server. Bakgrunnssynk er best-effort og styres av iOS.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("Innstillinger")
        }
    }
}
