import Foundation
import SwiftUI

@main
struct GasyncApp: App {
    @StateObject private var viewModel: SyncViewModel

    init() {
        let dependencies = AppDependencies()
        _viewModel = StateObject(wrappedValue: SyncViewModel(dependencies: dependencies))
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            let background = BackgroundSyncManager(dependencies: dependencies)
            background.register()
            background.schedule()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
    }
}
