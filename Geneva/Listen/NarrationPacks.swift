import BackgroundAssets
import Foundation
import GenevaCore
import System
import os

/// The narration as Apple-hosted asset packs (docs/NARRATION_DOWNLOAD.md): one pack per book,
/// `audio-<BOOK>`, holding `Audio/<BOOK>-<NNN>.m4a`. The system downloads them (through the
/// `NarrationDownloader` extension when the app is closed) and never removes them while the app
/// is installed. The app has no network code of its own: it asks the system for a pack, and
/// the system fetches it from the App Store as it does the app.
nonisolated enum NarrationPacks {
    static func packID(_ book: String) -> String { "audio-\(book)" }

    /// The pack path of a track's audio file (name without extension).
    static func path(of file: String) -> FilePath { FilePath("Audio/\(file).m4a") }

    /// True when this build is set up for asset packs (Info.plist `BAHasManagedAssetPacks`).
    static var isConfigured: Bool {
        Bundle.main.object(forInfoDictionaryKey: "BAHasManagedAssetPacks") as? Bool == true
    }

    /// Where a build's audio comes from: inside the app when the bundle carries it (a debug build
    /// made where the audio is, `Resources/Audio` or an edition's `Bundle/Audio`), else the packs
    /// when the build is set up for them (every app since 1.2), else nowhere.
    static func source(timing: TimingStore, bundle: Bundle = .main) -> NarrationSource {
        guard timing.isAvailable else { return .none }
        if let first = timing.firstTrack.flatMap({ timing.track($0) }), bundle.url(forResource: first.file, withExtension: "m4a") != nil {
            return .inApp
        }
        return isConfigured ? .download : .none
    }

    /// The file to play for a track, or nil when it is not on the device.
    static func url(of file: String, source: NarrationSource, bundle: Bundle = .main) -> URL? {
        switch source {
        case .inApp:
            return bundle.url(forResource: file, withExtension: "m4a")
        case .download:
            guard let url = try? AssetPackManager.shared.url(for: path(of: file)),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        case .none:
            return nil
        }
    }
}

/// `NarrationFetching` over `AssetPackManager`.
nonisolated struct AssetPackFetcher: NarrationFetching {
    private static let log = Logger(subsystem: "com.manugames.geneva", category: "narration")

    func isOnDevice(book: String) async -> Bool {
        // The pack's first track is on the device. Purely local: `assetPackIsAvailableLocally`
        // refreshes the manifest from the server first (seen on the iOS 27.2 simulator, 7 s and
        // then a failure with no connection), and this is asked for all 66 books at every launch.
        guard let url = try? AssetPackManager.shared.url(for: NarrationPacks.path(of: "\(book)-001")) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func fetch(book: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        let manager = AssetPackManager.shared
        let id = NarrationPacks.packID(book)
        do {
            let pack = try await manager.assetPack(withID: id)
            let updates = manager.statusUpdates(forAssetPackWithID: id)
            let watcher = Task {
                for await update in updates {
                    if case .downloading(_, let p) = update { progress(p.fractionCompleted) }
                }
            }
            defer { watcher.cancel() }
            if #available(iOS 26.4, tvOS 26.4, visionOS 26.4, macOS 26.4, *) {
                try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: false)
            } else {
                try await manager.ensureLocalAvailability(of: pack)
            }
            progress(1)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.log.error("Pack \(id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            throw Self.reason(error)
        }
    }

    func remove(book: String) async throws {
        try await AssetPackManager.shared.remove(assetPackWithID: NarrationPacks.packID(book))
    }

    func availableCapacity() -> Int64? {
        // The app's own container is on the volume the packs go to, and always exists.
        #if os(tvOS)
        // tvOS has no "important usage" figure; the plain free space stands in for it.
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init)
        #else
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
        #endif
    }

    /// What a failure means for the interface: no space, no connection, or anything else.
    static func reason(_ error: any Error) -> NarrationFetchError {
        var next: NSError? = error as NSError
        while let e = next {
            if e.domain == NSCocoaErrorDomain && e.code == CocoaError.fileWriteOutOfSpace.rawValue { return .notEnoughSpace }
            if e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC) { return .notEnoughSpace }
            if e.domain == NSURLErrorDomain {
                switch e.code {
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
                     NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed,
                     NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
                    return .offline
                default:
                    break
                }
            }
            next = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .other(String(describing: error))
    }
}
