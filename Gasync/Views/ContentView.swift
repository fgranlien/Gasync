import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: SyncViewModel

    var body: some View {
        TabView {
            SyncView(viewModel: viewModel)
                .tabItem { Label("Synk", systemImage: "arrow.triangle.2.circlepath") }
            SettingsView(viewModel: viewModel)
                .tabItem { Label("Innstillinger", systemImage: "gear") }
        }
    }
}

struct SyncView: View {
    @ObservedObject var viewModel: SyncViewModel

    var body: some View {
        NavigationStack {
            Form {
                Section("Synkronisering") {
                    Picker("Periode", selection: Binding(
                        get: { viewModel.selectedDays },
                        set: { viewModel.updateDays($0) }
                    )) {
                        ForEach([1, 7, 30, 90], id: \.self) { days in
                            Text("\(days) \(days == 1 ? "dag" : "dager")").tag(days)
                        }
                    }
                    Button {
                        Task { await viewModel.sync() }
                    } label: {
                        Label("Synkroniser nå", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(viewModel.isSyncing || !viewModel.hasAPIKey)
                    if viewModel.isSyncing {
                        ProgressView()
                    }
                    Text(viewModel.statusMessage)
                        .foregroundStyle(.secondary)
                    if let date = viewModel.lastSuccess {
                        Text("Sist fullført: \(date.formatted(date: .abbreviated, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                }

                if let result = viewModel.result {
                    Section("Siste resultat") {
                        LabeledContent("Prøver funnet", value: "\(result.fetchedSampleCount)")
                        LabeledContent("Nye", value: "\(result.saveResult.inserted)")
                        LabeledContent("Oppdatert", value: "\(result.saveResult.updated)")
                        LabeledContent("Uendret", value: "\(result.saveResult.unchanged)")
                    }
                    if !result.issues.isEmpty {
                        Section("Advarsler") {
                            ForEach(result.issues, id: \.self) { issue in
                                VStack(alignment: .leading) {
                                    Text(issue.metric).bold()
                                    if let date = issue.date {
                                        Text(date).font(.caption)
                                    }
                                    Text(issue.message).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("Lokal behandling") {
                    Text("Data hentes direkte fra Garmin til telefonen og skrives til Apple Helse. Gasync har ingen egen backend.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Gasync")
        }
    }
}
