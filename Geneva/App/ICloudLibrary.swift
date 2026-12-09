import Foundation
import GenevaCore
import os

private let cloudLog = Logger(subsystem: "com.manugames.geneva", category: "icloud")

/// Ties `LibraryCloudSync` to the reader's iCloud key-value store: reads it at launch and
/// whenever iCloud says it changed, and writes after the reader changes a bookmark, highlight
/// or note. Only those three are kept there, in the reader's own iCloud account. With no
/// iCloud account the store stays on the device and nothing is sent.
@MainActor
final class ICloudLibrary {
    private let sync: LibraryCloudSync
    private let store = NSUbiquitousKeyValueStore.default
    private var observer: NSObjectProtocol?

    init(model: AppModel) {
        sync = LibraryCloudSync(model: model, store: store)
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    cloudLog.error("iCloud key-value store is over its quota; the library stays on this device")
                }
                self?.sync.pull()
            }
        }
        store.synchronize()
        sync.pull()
    }

    /// Reads iCloud again (the app came to the front).
    func pull() {
        store.synchronize()
        sync.pull()
    }

    /// Writes anything still waiting (the app is leaving the front).
    func flush() {
        sync.flush()
        store.synchronize()
    }
}
