import Foundation

/// Keeps the reader's reading-plan progress (`plan-progress.json`: the plans followed, where
/// each began, what is ticked) in the same iCloud key-value store as the library, under a key of
/// its own, so a new or second device gets its place back. As with the library, every read is
/// merged (`PlanProgress.merge`), never taken whole, so no device can lose another's tick.
///
/// The store holds 1 MB for the whole app; the library may use up to `LibraryCloudSync.byteLimit`
/// and the plans up to `byteLimit`, which together stay under it. A whole M'Cheyne year ticked is
/// about 90 KB of JSON and a small part of that compressed.
@MainActor
public final class PlanCloudSync {
    public enum Status: Equatable, Sendable {
        /// The iCloud copy matches this device, as far as this device knows.
        case upToDate
        /// The progress no longer fits in its share of the store, even with the old takings
        /// back trimmed. It is still whole on this device and in the device's own backup.
        case tooLarge
    }

    public static let key = "plans-v1"
    /// With the library's 900,000 bytes, 1,000,000 in all: clear of the 1,048,576 iCloud allows.
    public static let byteLimit = 100_000
    /// When the progress is too large, the copy for iCloud keeps this many of each plan's
    /// takings back (the newest), which only stop another copy bringing a tick back.
    static let trimmedClearedLimit = 100

    public private(set) var status: Status = .upToDate
    private let model: AppModel
    private let store: CloudKeyValueStore
    private var pushTask: Task<Void, Never>?

    public init(model: AppModel, store: CloudKeyValueStore) {
        self.model = model
        self.store = store
        model.onPlanProgressChange = { [weak self] in self?.schedulePush() }
    }

    /// Call at launch and whenever iCloud says the store changed: merge what iCloud holds into
    /// the progress, then write back if this device holds something iCloud lacks.
    public func pull() {
        let stored = store.data(forKey: Self.key)
        let remote = stored.flatMap(Self.decode)
        // A copy this version cannot read (a newer one, or damaged) is left alone: writing over
        // it could lose what a newer version keeps there.
        if stored != nil, remote == nil { return }
        if let remote { model.mergePlansFromCloud(remote) }
        if remote != model.planProgress { push() }
    }

    /// Writes this device's progress to iCloud now.
    public func push() {
        pushTask?.cancel()
        pushTask = nil
        let progress = model.planProgress
        // A device that has never followed a plan leaves iCloud alone: a fresh install must not
        // write an empty copy before it has read the full one.
        guard !progress.enrollments.isEmpty || !progress.drops.isEmpty else { return }
        let stored = store.data(forKey: Self.key)
        if stored != nil, stored.flatMap(Self.decode) == nil { return }
        guard let data = Self.fitting(progress) else {
            status = .tooLarge
            return
        }
        status = .upToDate
        if stored != data { store.set(data, forKey: Self.key) }
    }

    /// A short wait gathers the ticks of a whole day ticked one reading after another.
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

    /// The progress as it goes to iCloud, within `byteLimit`: whole if it fits, else with the old
    /// takings back trimmed. nil when even that does not fit.
    static func fitting(_ progress: PlanProgress) -> Data? {
        if let data = encode(progress), data.count <= byteLimit { return data }
        if let data = encode(progress.trimmingCleared(to: trimmedClearedLimit)), data.count <= byteLimit { return data }
        return nil
    }

    static func encode(_ progress: PlanProgress) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let json = try? encoder.encode(progress) else { return nil }
        return try? (json as NSData).compressed(using: .zlib) as Data
    }

    /// nil for bytes this version cannot read (a newer schema, or damage).
    static func decode(_ data: Data) -> PlanProgress? {
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let progress = try? JSONDecoder().decode(PlanProgress.self, from: json) else { return nil }
        // `PlanProgress.init(from:)` raises an older number to the current one; a newer stays newer.
        guard progress.schemaVersion <= PlanProgress.currentSchemaVersion else { return nil }
        return progress
    }
}

extension PlanProgress {
    /// A copy whose runs keep only the `limit` newest takings back each.
    func trimmingCleared(to limit: Int) -> PlanProgress {
        var copy = self
        copy.trimCleared(to: limit)
        return copy
    }
}
