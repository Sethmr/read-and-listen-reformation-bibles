import Foundation

/// The little of `NSUbiquitousKeyValueStore` this needs, so tests can stand in for iCloud.
public protocol CloudKeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

extension NSUbiquitousKeyValueStore: CloudKeyValueStore {}

/// Keeps the reader's bookmarks, highlights and notes in their own iCloud key-value store, so a
/// new or second device gets them back. Nothing else is stored there and nobody but the reader's
/// own devices can read it. With no iCloud account the store is simply local and nothing leaves.
///
/// One key holds the whole `SyncedLibrary` as compressed JSON. Every read is merged, never
/// taken whole (`SavedLibrary.merge`), so two devices cannot overwrite each other.
@MainActor
public final class LibraryCloudSync {
    public enum Status: Equatable, Sendable {
        /// The iCloud copy matches this device, as far as this device knows.
        case upToDate
        /// The library no longer fits in the space iCloud gives an app's key-value store. It is
        /// still whole on this device and in the device's own backup.
        case tooLarge
    }

    public static let key = "library-v1"
    /// iCloud's key-value store holds 1 MB for the whole app; stay clear of it.
    public static let byteLimit = 900_000

    public private(set) var status: Status = .upToDate
    private let model: AppModel
    private let store: CloudKeyValueStore
    private var pushTask: Task<Void, Never>?

    public init(model: AppModel, store: CloudKeyValueStore) {
        self.model = model
        self.store = store
        model.onLibraryChange = { [weak self] in self?.schedulePush() }
    }

    /// Call at launch and whenever iCloud says the key changed: merge what iCloud holds into the
    /// library, then write back if this device holds something iCloud lacks.
    public func pull() {
        let remote = store.data(forKey: Self.key).flatMap(Self.decode)
        if let remote { model.mergeFromCloud(remote) }
        if remote != model.library.synced { push() }
    }

    /// Writes this device's library to iCloud now.
    public func push() {
        pushTask?.cancel()
        pushTask = nil
        let library = model.library.synced
        // A device with nothing to keep leaves iCloud alone: a fresh install must not write an
        // empty library before it has read the full one.
        guard !library.isEmpty, let data = Self.encode(library) else { return }
        guard data.count <= Self.byteLimit else {
            status = .tooLarge
            return
        }
        status = .upToDate
        if store.data(forKey: Self.key) != data { store.set(data, forKey: Self.key) }
    }

    /// A short wait gathers the saves made while a note is being typed.
    private func schedulePush() {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.push()
        }
    }

    /// Call when the app leaves the foreground, so a pending write is not lost.
    public func flush() {
        if pushTask != nil { push() }
    }

    // MARK: Coding

    static func encode(_ library: SyncedLibrary) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let json = try? encoder.encode(library) else { return nil }
        return try? (json as NSData).compressed(using: .zlib) as Data
    }

    /// nil for bytes this version cannot read (a newer schema, or damage): they are left alone.
    static func decode(_ data: Data) -> SyncedLibrary? {
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let library = try? JSONDecoder().decode(SyncedLibrary.self, from: json),
              library.schemaVersion <= SyncedLibrary.currentSchemaVersion else { return nil }
        return library
    }
}
