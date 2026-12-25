import BackgroundTasks
import Foundation

struct BackgroundSyncManager: Sendable {
    static let identifier = "no.fgranlien.Gasync.sync"
    let dependencies: AppDependencies

    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: nil) { task in
            handle(task)
        }
    }

    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handle(_ task: BGTask) {
        guard let refreshTask = task as? BGAppRefreshTask else {
            task.setTaskCompleted(success: false)
            return
        }
        schedule()
        let work = Task {
            do {
                guard try await dependencies.healthStore.requestAuthorization() else {
                    refreshTask.setTaskCompleted(success: false)
                    return
                }
                dependencies.progress.recordAttempt()
                let result = try await dependencies.makeSyncEngine().sync(days: 1)
                if result.issues.isEmpty {
                    dependencies.progress.recordSuccess(result.completedAt)
                }
                refreshTask.setTaskCompleted(success: result.issues.isEmpty)
            } catch {
                refreshTask.setTaskCompleted(success: false)
            }
        }
        refreshTask.expirationHandler = {
            work.cancel()
        }
    }
}
