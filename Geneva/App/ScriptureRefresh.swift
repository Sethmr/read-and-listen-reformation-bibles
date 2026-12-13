import BackgroundTasks
import Foundation
import os

private let refreshLog = Logger(subsystem: "com.manugames.geneva", category: "reminders")

/// Tops up the scripture notifications' rolling window while the app is not opened
/// (docs/REMINDERS.md): a background app refresh, at the system's discretion, that schedules the
/// next verses again. Without it the window still refills whenever the app is opened or left;
/// with a short interval it could otherwise run dry after about two days.
enum ScriptureRefresh {
    /// `<bundle id>.scripture`, listed in Config/Info.plist (BGTaskSchedulerPermittedIdentifiers).
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "com.manugames.geneva") + ".scripture" }

    /// Before the app finishes launching (the system's rule for registering).
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                let work = Task { @MainActor in
                    await PlanReminders.shared.reschedule()
                    ScriptureRefresh.submit(isOn: true)
                    task.setTaskCompleted(success: true)
                }
                task.expirationHandler = { work.cancel() }
            }
        }
    }

    /// Asks for the next refresh, no sooner than six hours away; cancels it when verses are off.
    static func submit(isOn: Bool) {
        guard isOn else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            refreshLog.notice("The verses' background refresh was not scheduled: \(String(describing: error), privacy: .public)")
        }
    }
}
