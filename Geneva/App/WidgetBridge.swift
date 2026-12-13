import GenevaCore
import Observation
import os
import UIKit
import WidgetKit

private let widgetLog = Logger(subsystem: "com.manugames.geneva", category: "widgets")

/// Keeps the widgets' file (`WidgetSnapshot`, docs/WIDGETS.md) in the App Group container up to
/// date. It watches what the snapshot is made of (the place, the plans, where listening stopped,
/// the theme and spelling) and writes a new file shortly after a change, then asks WidgetKit to
/// redraw. A build without the App Group entitlement has no container, and this does nothing.
///
/// Redraws are free while the app is in front. In the background (listening with the screen
/// off, where the page follows the voice) the system rations them, so they come at most every
/// 15 minutes there, and once more when the app goes to the background.
@MainActor
final class WidgetBridge {
    static let shared = WidgetBridge()

    /// After the last change, before the file is written: a run of page turns is one write.
    private static let settle: Duration = .seconds(1.5)
    private static let backgroundReloadInterval: TimeInterval = 15 * 60

    private let directory = AppGroup.containerURL()
    private weak var model: AppModel?
    private var written: WidgetSnapshot?
    private var lastReload: Date = .distantPast
    private var reloadOwed = false
    private var pending: Task<Void, Never>?

    func attach(_ model: AppModel) {
        guard let directory else { return }
        self.model = model
        written = WidgetSnapshot.load(from: directory)
        track()
        write()
    }

    /// The scene is leaving the front: write now and redraw if anything is owed.
    func flush() {
        guard model != nil else { return }
        pending?.cancel()
        pending = nil
        write(forceReload: reloadOwed)
    }

    private func snapshot(of model: AppModel) -> WidgetSnapshot {
        WidgetSnapshot(model: model, dayTitle: { PlanText.dayTitle($0, day: $1) })
    }

    /// Observes everything `snapshot(of:)` reads, once; asks again after each change.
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
            self?.write()
        }
    }

    private func write(forceReload: Bool = false) {
        guard let model, let directory else { return }
        let snapshot = snapshot(of: model)
        if snapshot != written {
            do {
                try snapshot.save(to: directory)
                written = snapshot
                reloadOwed = true
            } catch {
                widgetLog.error("The widgets' file could not be written: \(String(describing: error), privacy: .public)")
                return
            }
        }
        guard reloadOwed else { return }
        let inFront = UIApplication.shared.applicationState == .active
        guard forceReload || inFront || Date.now.timeIntervalSince(lastReload) >= Self.backgroundReloadInterval else { return }
        WidgetCenter.shared.reloadAllTimelines()
        lastReload = .now
        reloadOwed = false
    }
}
