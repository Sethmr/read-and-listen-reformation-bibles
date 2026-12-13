import Foundation
import GenevaCore
import os

private let cloudLog = Logger(subsystem: "com.manugames.geneva", category: "icloud")

/// Ties `LibraryCloudSync` and `PlanCloudSync` to the reader's iCloud key-value store: reads it
/// at launch and whenever iCloud says it changed, and writes after the reader changes a
/// bookmark, highlight or note, or their reading plans. Only those are kept there, in the
/// reader's own iCloud account, each under its own key. With no iCloud account the store stays
/// on the device and nothing is sent.
@MainActor
final class ICloudLibrary {
    private let sync: LibraryCloudSync
    private let plans: PlanCloudSync
    private let store = NSUbiquitousKeyValueStore.default
    private var observer: NSObjectProtocol?

    init(model: AppModel) {
        sync = LibraryCloudSync(model: model, store: store)
        plans = PlanCloudSync(model: model, store: store)
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    cloudLog.error("iCloud key-value store is over its quota; the library and plans stay on this device")
                }
                self?.sync.pull()
                self?.plans.pull()
            }
        }
        store.synchronize()
        sync.pull()
        plans.pull()
    }

    /// Reads iCloud again (the app came to the front).
    func pull() {
        store.synchronize()
        sync.pull()
        plans.pull()
    }

    /// Writes anything still waiting (the app is leaving the front).
    func flush() {
        sync.flush()
        plans.flush()
        store.synchronize()
    }
}
