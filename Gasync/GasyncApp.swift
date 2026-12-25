import SwiftUI

@main
struct GasyncApp: App {
    @StateObject private var viewModel: SyncViewModel

    init() {
        let dependencies = AppDependencies()
        _viewModel = StateObject(wrappedValue: SyncViewModel(dependencies: dependencies))
        let background = BackgroundSyncManager(dependencies: dependencies)
        background.register()
        background.schedule()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
    }
}
