import Foundation
import Observation

// The narration a book at a time (Apple TV, docs/APPLE_PLATFORMS.md). An Apple TV has little room
// for apps, so it never downloads the whole narration (1.2 GB): the book chosen is fetched when it
// is chosen, the next book while the last chapter of one plays, and books not used lately are
// removed again so the narration on the device stays under a budget. The packs and the system
// side are the same as on iPhone (`NarrationFetching`, Apple-hosted asset packs); only the policy
// differs, so it lives here, beside `Narration`, which still knows which books are on the device.

/// `narration-on-demand.json` in the save directory.
struct NarrationOnDemandRecord: Codable, Equatable, Sendable {
    static let fileName = "narration-on-demand.json"
    /// The reader said yes to "download each book as you choose it".
    var allowed: Bool
    /// Books used lately, most recent first.
    var recent: [String]

    static func load(from directory: URL) -> NarrationOnDemandRecord? {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { _ in true })
    }

    func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }
}

/// Downloads the narration one book at a time, when it is needed, within a storage budget.
@MainActor @Observable
public final class NarrationOnDemand {
    /// What the narration may hold on an Apple TV: about four books of average length, and always
    /// the book being heard, however long (Psalms, the longest, is about 72 MB).
    public static let defaultBudget: Int64 = 300_000_000

    public let narration: Narration
    public let budget: Int64
    /// The reader said yes to downloading each book as it is chosen. Asked once, with the size.
    public private(set) var allowed: Bool
    /// The book being downloaded now, if any.
    public private(set) var fetching: String?
    /// 0...1 of `fetching`.
    public private(set) var fraction: Double = 0
    /// Why the last download stopped; cleared by the next one.
    public private(set) var failure: NarrationFetchError?
    /// Books used lately, most recent first.
    public private(set) var recent: [String]

    @ObservationIgnored private let fetcher: (any NarrationFetching)?
    @ObservationIgnored private let saveDirectory: URL?
    @ObservationIgnored private var tasks: [String: Task<Bool, Never>] = [:]

    public init(narration: Narration, fetcher: (any NarrationFetching)?, saveDirectory: URL?,
                budget: Int64 = NarrationOnDemand.defaultBudget) {
        self.narration = narration
        self.fetcher = fetcher
        self.saveDirectory = saveDirectory
        self.budget = budget
        let record = saveDirectory.flatMap(NarrationOnDemandRecord.load(from:))
        allowed = record?.allowed ?? false
        recent = (record?.recent ?? []).filter(narration.books.contains)
    }

    // MARK: State

    /// The question is due before the first book is downloaded.
    public var needsConsent: Bool { narration.source == .download && !allowed }

    /// True when the book can be played now.
    public func isReady(_ book: String) -> Bool { narration.isOnDevice(book) }

    /// The size of one book's narration, when the sizes file gives it.
    public func size(of book: String) -> Int64? { narration.sizes?.books[book] }

    // MARK: Actions

    /// Yes: books are downloaded as they are chosen.
    public func allow() {
        allowed = true
        save()
    }

    /// The reader withdrew the yes (Settings): nothing more is downloaded, and every book is removed.
    public func withdraw() async {
        allowed = false
        for task in tasks.values { task.cancel() }
        tasks = [:]
        fetching = nil
        save()
        guard let fetcher else { return }
        for book in narration.books where narration.isOnDevice(book) {
            if (try? await fetcher.remove(book: book)) != nil { narration.noteRemoved(book) }
        }
        recent = []
        save()
    }

    /// Makes the book playable: at once when it is on the device, else after downloading it (only
    /// once the reader has allowed it). Returns false when it is not playable: not allowed yet, or
    /// the download failed (`failure` says why). Then removes books not used lately, beyond the budget.
    @discardableResult
    public func ensure(_ book: String) async -> Bool {
        switch narration.source {
        case .inApp: return true
        case .none: return false
        case .download: break
        }
        if narration.isOnDevice(book) {
            touch(book)
            await trim(keeping: [book])
            return true
        }
        guard allowed, let fetcher, narration.books.contains(book) else { return false }
        if let running = tasks[book] { return await running.value }
        let task = Task { [weak self] () -> Bool in
            guard let self else { return false }
            return await self.download(book, with: fetcher)
        }
        tasks[book] = task
        let ok = await task.value
        tasks[book] = nil
        return ok
    }

    /// Fetches a book ahead of need (the next book while the last chapter of one plays), without
    /// making anyone wait. Only once the reader has allowed downloads.
    public func prefetch(_ book: String) {
        guard narration.source == .download, allowed, !narration.isOnDevice(book), tasks[book] == nil else { return }
        Task { await self.ensure(book) }
    }

    // MARK: Policy (pure, tested)

    /// The books to remove so the narration on the device fits `budget`: everything on the device
    /// is ranked by `recent` (books missing from it count as least recent, in Bible order from the
    /// end), the books in `keep` are never removed and are counted first, then books are kept from
    /// the most recent down while they fit. A book of unknown size counts as zero.
    nonisolated public static func evictions(recent: [String], onDevice: [String], keep: Set<String>,
                                             sizes: [String: Int64], budget: Int64) -> [String] {
        let here = Set(onDevice)
        let ranked = recent.filter(here.contains) + onDevice.filter { !recent.contains($0) }.reversed()
        var used = keep.intersection(here).reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
        var out: [String] = []
        for book in ranked where !keep.contains(book) {
            let size = sizes[book] ?? 0
            if used + size <= budget {
                used += size
            } else {
                out.append(book)
            }
        }
        return out
    }

    // MARK: Private

    private func download(_ book: String, with fetcher: any NarrationFetching) async -> Bool {
        fetching = book
        fraction = 0
        failure = nil
        defer { if fetching == book { fetching = nil } }
        // Room first: what is not needed goes before the new book arrives.
        await trim(keeping: [book], extra: size(of: book) ?? 0)
        do {
            try await fetcher.fetch(book: book) { [weak self] value in
                Task { @MainActor in
                    guard let self, self.fetching == book else { return }
                    self.fraction = value
                }
            }
        } catch is CancellationError {
            return false
        } catch let error as NarrationFetchError {
            failure = error
            return false
        } catch {
            failure = .other(error.localizedDescription)
            return false
        }
        guard !Task.isCancelled, allowed else { return false }
        fraction = 1
        narration.noteArrived(book)
        touch(book)
        return true
    }

    private func touch(_ book: String) {
        guard recent.first != book else { return }
        recent.removeAll { $0 == book }
        recent.insert(book, at: 0)
        save()
    }

    /// Removes books not used lately until what stays, plus `extra` bytes about to arrive, fits.
    private func trim(keeping keep: Set<String>, extra: Int64 = 0) async {
        guard let fetcher else { return }
        let onDevice = narration.books.filter(narration.isOnDevice)
        let sizes = narration.sizes?.books ?? [:]
        // Books being fetched right now stay too.
        let keep = keep.union(tasks.keys)
        for book in Self.evictions(recent: recent, onDevice: onDevice, keep: keep, sizes: sizes, budget: budget - extra) {
            do {
                try await fetcher.remove(book: book)
                narration.noteRemoved(book)
                recent.removeAll { $0 == book }
            } catch {
                // Left on the device, and still playable; tried again next time.
            }
        }
        save()
    }

    private func save() {
        guard let saveDirectory else { return }
        try? NarrationOnDemandRecord(allowed: allowed, recent: recent).save(to: saveDirectory)
    }
}
