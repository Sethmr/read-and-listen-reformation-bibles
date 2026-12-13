import GenevaCore
import Observation
import os
import UIKit

private let linkLog = Logger(subsystem: "com.manugames.geneva", category: "links")

/// Carries out the links the widgets open the app with (`AppLink`, URL scheme = the app's
/// bundle id) and the Siri and Shortcuts actions (AppShortcuts.swift). Reading and listening
/// act on the model at once; RootView watches `revealToken` to close whatever sheet covers the
/// page, and `PlanReminders.planToOpen` (the reminder's own path) to open a plan.
@MainActor @Observable
final class AppLinks {
    static let shared = AppLinks()

    /// Bumped when a link moved the reader or started listening: RootView closes any sheet so
    /// the page is what the reader sees.
    private(set) var revealToken = 0
    /// Bumped when a link asked for the list of plans with none named.
    private(set) var plansToken = 0

    @ObservationIgnored private(set) weak var model: AppModel?

    func attach(_ model: AppModel) { self.model = model }

    /// The app's own scheme: its bundle id.
    static var scheme: String { Bundle.main.bundleIdentifier ?? "com.manugames.geneva" }

    /// Opens a URL given to the app. Returns false for one that is not the app's.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let link = AppLink(url: url, scheme: Self.scheme) else {
            linkLog.notice("Not a link of this app: \(url.absoluteString, privacy: .public)")
            return false
        }
        perform(link)
        return true
    }

    /// Carries out a link. Listening that cannot start opens the reader at the verse instead,
    /// and the reason goes to the log (the player bar shows it once a session is open).
    func perform(_ link: AppLink) {
        guard let model else { return }
        switch link {
        case .read(let ref):
            model.go(to: ref)
            revealToken &+= 1
        case .listen(let ref):
            if !listen(from: ref), let ref { model.go(to: ref) }
            revealToken &+= 1
        case .plan(let id):
            PlanReminders.shared.planToOpen = id
        }
    }

    /// Opens the list of reading plans.
    func openPlans() { plansToken &+= 1 }

    /// Starts listening at `ref`, or with nil carries on where listening stopped (or, never
    /// having listened, from the place being read). Returns false when it cannot play.
    @discardableResult
    func listen(from ref: VerseRef?) -> Bool {
        guard let model else { return false }
        let listening = model.listening
        guard let ref else {
            if listening.isActive, listening.isPlaying { return true }
            if listening.resume() { return true }
            guard listening.problem == nil else { return logProblem() }
            return listening.start(at: model.position) || logProblem()
        }
        return listening.start(at: ref) || logProblem()
    }

    private func logProblem() -> Bool {
        let message = model?.listening.problem?.message ?? "unknown"
        linkLog.notice("Listening from a link could not start: \(message, privacy: .public)")
        return false
    }

    /// The reading to open for "today's reading": the next one of the first plan being read
    /// (not paused or finished). nil when no plan has one.
    var todaysReading: (plan: ReadingPlan, start: VerseRef)? {
        guard let model else { return nil }
        for status in model.followedPlans where !status.enrollment.isPaused && !status.isFinished {
            guard let day = status.currentDay, let readings = status.plan.day(day)?.readings else { continue }
            if let index = readings.indices.first(where: { !status.isDone(day: day, reading: $0) }) {
                return (status.plan, readings[index].start)
            }
        }
        return nil
    }
}
