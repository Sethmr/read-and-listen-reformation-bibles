#if os(iOS) && !targetEnvironment(macCatalyst)
import GenevaCore
import Observation
import os
import WatchConnectivity

private let watchLog = Logger(subsystem: "com.manugames.geneva", category: "watch")

/// Keeps the Apple Watch app up to date and carries out what it asks (docs/APPLE_PLATFORMS.md).
/// The watch is sent the same summary the widgets show (`WidgetSnapshot`: the place, where
/// listening stopped, today's plan reading) as WatchConnectivity's application context, so it
/// has the latest when it next looks; the watch sends back a link ("listen from here"), carried
/// out as a widget's link is. Between the reader's own phone and watch; nothing leaves them.
/// With no watch paired, or the watch app not installed, nothing is sent.
@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()

    private static let settle: Duration = .seconds(1.5)
    private weak var model: AppModel?
    private var sent: WidgetSnapshot?
    private var pending: Task<Void, Never>?

    func attach(_ model: AppModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        let session = WCSession.default
        session.delegate = self
        session.activate()
        track()
    }

    private func snapshot(of model: AppModel) -> WidgetSnapshot {
        WidgetSnapshot(model: model, dayTitle: { PlanText.dayTitle($0, day: $1) })
    }

    /// Observes what the snapshot is made of, once; asks again after each change.
    private func track() {
        guard let model else { return }
        withObservationTracking {
            _ = snapshot(of: model)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changed()
                self?.track()
            }
        }
    }

    private func changed() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
            self?.send()
        }
    }

    private func send() {
        let session = WCSession.default
        guard let model, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let snapshot = snapshot(of: model)
        guard snapshot != sent else { return }
        do {
            try session.updateApplicationContext(WatchLink.context(for: snapshot))
            sent = snapshot
        } catch {
            watchLog.error("The watch could not be sent the place: \(String(describing: error), privacy: .public)")
        }
    }

    private func receive(_ message: [String: Any]) {
        guard let link = WatchLink.link(in: message, scheme: AppLinks.scheme) else { return }
        AppLinks.shared.perform(link)
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.send() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // A different watch was chosen: talk to it from now on.
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.sent = nil
            self.send()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let box = MessageBox(message)
        Task { @MainActor in self.receive(box.message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let box = MessageBox(message)
        Task { @MainActor in self.receive(box.message) }
        replyHandler([:])
    }
}

/// Carries a received dictionary (strings only) to the main actor.
nonisolated private struct MessageBox: @unchecked Sendable {
    let message: [String: Any]
    init(_ message: [String: Any]) { self.message = message }
}
#endif
