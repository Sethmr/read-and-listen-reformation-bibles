import Foundation
import Observation

// The narration as a download (docs/NARRATION_DOWNLOAD.md). The text is in the app; the audio
// of each book is a separate pack the reader chooses to download. Nothing here talks to the
// system: the app hands over a `NarrationFetching` that does (Apple-hosted asset packs), and
// tests hand over a fake.

/// Where the audio of a build comes from.
public enum NarrationSource: Equatable, Sendable {
    /// Every track is inside the app (the sibling editions, a debug build with `Resources/Audio`).
    /// Nothing to download, nothing to offer.
    case inApp
    /// One downloadable pack per book.
    case download
    /// No narration at all in this build.
    case none
}

/// The reader's answer to "Download the narration?".
public enum NarrationChoice: String, Codable, Sendable {
    /// Not asked yet: the first-run card is due.
    case undecided
    /// Yes: download every book, and carry on after a relaunch until all are on the device.
    case wanted
    /// Not now. Listen buttons and Settings still offer it.
    case declined
}

/// What the download is doing.
public enum NarrationPhase: Equatable, Sendable {
    case idle
    case downloading
    /// Stopped for want of space: `needed` more bytes must be free.
    case needsSpace(needed: Int64)
    /// Stopped by an error; the message is for the reader. "Try again" restarts.
    case failed(String)
    /// Every book is on the device.
    case complete
}

/// Why a fetch failed, as far as the interface cares.
public enum NarrationFetchError: Error, Equatable, Sendable {
    case notEnoughSpace
    /// No connection, or the server could not be reached.
    case offline
    case other(String)
}

/// The system side of the download: asset packs on Apple platforms, a fake in tests.
/// Every method may be called from any task.
public protocol NarrationFetching: Sendable {
    /// True when the book's audio is on the device now. Cheap; called for every book at launch.
    func isOnDevice(book: String) async -> Bool
    /// Downloads the book's audio and returns when it is on the device. `progress` gets the
    /// fraction (0...1) of this book as it arrives. A book already on the device returns at once.
    func fetch(book: String, progress: @escaping @Sendable (Double) -> Void) async throws
    /// Deletes the book's audio from the device.
    func remove(book: String) async throws
    /// Free space for an important download, in bytes; nil if unknown.
    func availableCapacity() -> Int64?
}

/// `narration-sizes.json` beside the Bible data: the bytes of each book's audio, written by
/// `tools/build_asset_packs.py`, so the app can state the size before anything is downloaded.
public struct NarrationSizes: Codable, Equatable, Sendable {
    public static let fileName = "narration-sizes.json"
    public var voice: String
    /// Book id to the bytes of all its audio files.
    public var books: [String: Int64]
    /// The length of all the audio, in seconds.
    public var seconds: Int?

    public init(voice: String, books: [String: Int64], seconds: Int? = nil) {
        self.voice = voice
        self.books = books
        self.seconds = seconds
    }

    public var total: Int64 { books.values.reduce(0, +) }

    /// Whole hours of audio, rounded down to ten ("more than 80 hours"); nil when unknown or
    /// under ten hours.
    public var roundedHours: Int? {
        guard let seconds, seconds >= 36_000 else { return nil }
        return seconds / 36_000 * 10
    }

    public static func load(from directory: URL) -> NarrationSizes? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(NarrationSizes.self, from: data)
    }
}

/// `narration.json` in the save directory: the reader's choice, the books last found on the
/// device (so a play at launch, from the lock screen or CarPlay, works before the system has been
/// asked again; `configure` then checks them), and whether this install came from a version with
/// the narration inside the app.
struct NarrationRecord: Codable, Equatable, Sendable {
    static let fileName = "narration.json"
    var choice: NarrationChoice
    var onDevice: [String]?
    var updatedFromInApp: Bool?

    static func load(from directory: URL) -> NarrationRecord? {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { _ in true })
    }

    func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }
}

/// The narration download: the reader's choice, which books are on the device, and the download
/// itself. Owned by `AppModel` as `model.narration`.
@MainActor @Observable
public final class Narration {
    /// Books fetched at the same time. Two keeps a large book from holding up the rest without
    /// asking the system for all 66 at once.
    public static let parallelFetches = 2

    public private(set) var source: NarrationSource = .inApp
    public private(set) var choice: NarrationChoice
    public private(set) var phase: NarrationPhase = .idle
    /// Books whose audio is on the device (download source only; `inApp` counts every book).
    public private(set) var onDevice: Set<String> = []
    /// Bytes on the device or arrived so far, for the progress bar.
    public private(set) var bytesDone: Int64 = 0
    /// Set when a listen button was pressed on a book that is not here: the app shows the card.
    public var offerShown = false
    /// True when this install had the narration inside the app before (an update from 1.1 or
    /// earlier): the card says the update moved it to a download.
    public private(set) var hadNarrationInApp = false

    /// Books with a recording, in listening order.
    public let books: [String]
    public let sizes: NarrationSizes?
    @ObservationIgnored private let saveDirectory: URL?
    @ObservationIgnored private var fetcher: (any NarrationFetching)?
    @ObservationIgnored private var run: Task<Void, Never>?
    /// Bumped for every download started, so a cancelled one finishing late changes nothing.
    @ObservationIgnored private var runID = 0
    /// The bytes of each book in flight.
    @ObservationIgnored private var inFlight: [String: Int64] = [:]
    /// Read once at launch, so a later save of the reading place does not make a new install
    /// look like an update.
    @ObservationIgnored private let foundOlderState: Bool
    /// Books that finished downloading while `configure` was asking the system.
    @ObservationIgnored private var inFlightDone: Set<String> = []

    /// `books`: the books that have word timings (and so a recording), in listening order.
    /// `foundOlderState`: the save directory already held a reading state from an earlier
    /// version when the app started.
    public init(books: [String], sizes: NarrationSizes?, saveDirectory: URL?, foundOlderState: Bool = false) {
        self.books = books
        self.sizes = sizes
        self.saveDirectory = saveDirectory
        let record = saveDirectory.flatMap(NarrationRecord.load(from:))
        choice = record?.choice ?? .undecided
        // Decided once, at the first launch of a version with this record: later launches of a
        // fresh install also find a reading state, and must not take it for an update.
        self.foundOlderState = record?.updatedFromInApp ?? foundOlderState
        onDevice = Set(record?.onDevice ?? []).intersection(books)
        if record == nil { save() }
        recount()
    }

    // MARK: Setup

    /// The app calls this once at launch: `start` at once, then `refresh`.
    /// `askIfUndecided`: show the first-run card when the reader has not answered (false for a
    /// scripted debug launch).
    public func configure(source: NarrationSource, fetcher: (any NarrationFetching)? = nil,
                          askIfUndecided: Bool = true) async {
        start(source: source, fetcher: fetcher)
        await refresh(askIfUndecided: askIfUndecided)
    }

    /// Sets where the audio comes from, at once, before anything can play: until `refresh` has
    /// asked the system, the books saved in `narration.json` count as on the device, so a play
    /// at launch (lock screen, CarPlay) works.
    public func start(source: NarrationSource, fetcher: (any NarrationFetching)? = nil) {
        self.source = source
        self.fetcher = fetcher
        hadNarrationInApp = source == .download && foundOlderState && choice == .undecided
        switch source {
        case .inApp: phase = .complete
        case .none: phase = .idle
        case .download: phase = isComplete ? .complete : .idle
        }
    }

    /// Asks the system which books are on the device, then carries on a download the reader
    /// asked for in an earlier launch, or shows the card if they have not answered.
    public func refresh(askIfUndecided: Bool = true) async {
        guard source == .download, let fetcher else { return }
        var here: Set<String> = []
        for book in books where await fetcher.isOnDevice(book: book) { here.insert(book) }
        // A book that arrived while this was being asked stays.
        onDevice = here.union(inFlightDone)
        inFlightDone = []
        recount()
        save()
        if isComplete {
            phase = .complete
        } else if choice == .wanted {
            resume()
        } else if askIfUndecided, shouldAskAtLaunch {
            offerShown = true
        }
    }

    // MARK: State

    /// The total size of the narration, in bytes (0 when the sizes file is missing).
    public var totalBytes: Int64 { sizes?.total ?? 0 }

    /// What is still to download, in bytes.
    public var remainingBytes: Int64 { max(totalBytes - bytesDone, 0) }

    /// 0...1 for the progress bar.
    public var fraction: Double {
        guard totalBytes > 0 else { return isComplete ? 1 : 0 }
        return min(Double(bytesDone) / Double(totalBytes), 1)
    }

    public var isComplete: Bool {
        switch source {
        case .inApp: true
        case .none: false
        case .download: books.allSatisfy(onDevice.contains)
        }
    }

    /// True when the reader may play this book now.
    public func isOnDevice(_ book: String) -> Bool {
        switch source {
        case .inApp: true
        case .none: false
        case .download: onDevice.contains(book)
        }
    }

    /// The first-run card is due: a downloadable narration the reader has not answered about.
    public var shouldAskAtLaunch: Bool { source == .download && choice == .undecided && !isComplete }

    /// A listen button that finds the book missing calls this; the app shows the card.
    public func offer() {
        guard source == .download else { return }
        offerShown = true
    }

    /// How many books are on the device (download source).
    public var booksOnDevice: Int { books.filter(onDevice.contains).count }

    // MARK: Actions

    /// Yes: download every book, starting with `firstBook` (the book being read) and going on
    /// in order from there.
    public func download(startingWith firstBook: String? = nil) {
        guard source == .download else { return }
        setChoice(.wanted)
        resume(startingWith: firstBook)
    }

    /// Not now. Nothing on the device is removed.
    public func decline() {
        guard source == .download else { return }
        stop()
        setChoice(.declined)
        if phase == .downloading { phase = .idle }
    }

    /// Stops the download and deletes every book from the device, to give the space back.
    public func removeAll() async {
        guard source == .download, let fetcher else { return }
        stop()
        setChoice(.declined)
        for book in onDevice.sorted() {
            do {
                try await fetcher.remove(book: book)
                onDevice.remove(book)
                save()
            } catch {
                // What could not be removed stays listed as on the device, and playable.
            }
        }
        inFlight = [:]
        recount()
        phase = isComplete ? .complete : .idle
    }

    /// Carries on a wanted download (after "Try again", a relaunch, or space freed).
    public func resume(startingWith firstBook: String? = nil) {
        guard source == .download, choice == .wanted, let fetcher, run == nil else { return }
        let order = Self.order(books: books, missing: Set(books).subtracting(onDevice), first: firstBook)
        guard !order.isEmpty else {
            phase = .complete
            return
        }
        if let needed = shortfall(for: order, capacity: fetcher.availableCapacity()) {
            phase = .needsSpace(needed: needed)
            return
        }
        phase = .downloading
        runID += 1
        let id = runID
        run = Task { [weak self] in
            await self?.fetchAll(order, with: fetcher, id: id)
        }
    }

    /// Waits for the download now running, if any (tests).
    public func waitForDownload() async {
        await run?.value
    }

    // MARK: Book by book (NarrationOnDemand)

    /// A book arrived through `NarrationOnDemand` (Apple TV): playable from now on.
    func noteArrived(_ book: String) {
        guard source == .download, books.contains(book) else { return }
        onDevice.insert(book)
        inFlightDone.insert(book)
        recount()
        save()
        if isComplete { phase = .complete }
    }

    /// A book was removed through `NarrationOnDemand` to keep within its storage budget.
    func noteRemoved(_ book: String) {
        guard source == .download else { return }
        onDevice.remove(book)
        inFlightDone.remove(book)
        recount()
        save()
        if phase == .complete { phase = .idle }
    }

    // MARK: Order and space (pure, tested)

    /// The books still to fetch: `first` and the books after it in order, then the ones before
    /// it, so the reader's place comes first and the rest follow the Bible's order.
    nonisolated public static func order(books: [String], missing: Set<String>, first: String?) -> [String] {
        let wanted = books.filter(missing.contains)
        guard let first, let at = wanted.firstIndex(of: first) else { return wanted }
        return Array(wanted[at...] + wanted[..<at])
    }

    /// Bytes that must be freed before `books` can come down, or nil when there is room (or the
    /// free space is unknown). Keeps a margin of 200 MB for the rest of the phone.
    public func shortfall(for books: [String], capacity: Int64?) -> Int64? {
        guard let capacity, let sizes else { return nil }
        let need = books.reduce(Int64(0)) { $0 + (sizes.books[$1] ?? 0) } + Self.spaceMargin
        return capacity >= need ? nil : need - capacity
    }

    public static let spaceMargin: Int64 = 200_000_000

    // MARK: Private

    private func stop() {
        run?.cancel()
        run = nil
        runID += 1
        inFlight = [:]
        recount()
    }

    private func setChoice(_ new: NarrationChoice) {
        guard choice != new else { return }
        choice = new
        hadNarrationInApp = false
        save()
    }

    private func save() {
        guard let saveDirectory else { return }
        let record = NarrationRecord(choice: choice, onDevice: books.filter(onDevice.contains),
                                     updatedFromInApp: foundOlderState)
        try? record.save(to: saveDirectory)
    }

    private func recount() {
        guard let sizes else {
            bytesDone = 0
            return
        }
        bytesDone = onDevice.reduce(Int64(0)) { $0 + (sizes.books[$1] ?? 0) } + inFlight.values.reduce(0, +)
    }

    private func fetchAll(_ order: [String], with fetcher: any NarrationFetching, id: Int) async {
        var failure: NarrationFetchError?
        let owner = self
        await withTaskGroup(of: (String, NarrationFetchError?).self) { group in
            var next = order.makeIterator()
            func add() -> Bool {
                guard let book = next.next() else { return false }
                let size = sizes?.books[book] ?? 0
                group.addTask {
                    do {
                        try await fetcher.fetch(book: book) { fraction in
                            Task { @MainActor in owner.progress(book, Int64(Double(size) * fraction)) }
                        }
                        return (book, nil)
                    } catch let error as NarrationFetchError {
                        return (book, error)
                    } catch is CancellationError {
                        return (book, nil)
                    } catch {
                        return (book, .other(error.localizedDescription))
                    }
                }
                return true
            }
            for _ in 0..<Self.parallelFetches where !add() { break }
            for await (book, error) in group {
                inFlight[book] = nil
                if let error {
                    failure = failure ?? error
                    // One failure stops new work; the books already running finish.
                    continue
                }
                if !Task.isCancelled {
                    onDevice.insert(book)
                    inFlightDone.insert(book)
                    save()
                }
                recount()
                if failure == nil, !Task.isCancelled { _ = add() }
            }
        }
        // A download that was cancelled (Not now, Remove) leaves the state to what cancelled it.
        guard id == runID, !Task.isCancelled else { return }
        run = nil
        recount()
        if isComplete {
            phase = .complete
        } else if let failure {
            phase = Self.phase(for: failure, needed: remainingBytes + Self.spaceMargin - (fetcher.availableCapacity() ?? 0))
        } else {
            phase = .idle
        }
    }

    private func progress(_ book: String, _ bytes: Int64) {
        guard run != nil, phase == .downloading, !onDevice.contains(book) else { return }
        inFlight[book] = bytes
        recount()
    }

    static func phase(for error: NarrationFetchError, needed: Int64) -> NarrationPhase {
        switch error {
        case .notEnoughSpace: .needsSpace(needed: max(needed, 1))
        case .offline: .failed(phrase("The download stopped because there is no internet connection. It will carry on when you try again."))
        case .other: .failed(phrase("The download stopped. Try again in a moment."))
        }
    }
}

extension Int64 {
    /// "1.1 GB", "350 MB": the size as the interface states it.
    public var narrationSizeText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

extension AppModel {
    /// True when a listen button for this verse should offer the narration download instead of
    /// playing: the book has a recording, but it is a download not on the device yet.
    public func needsNarrationDownload(at ref: VerseRef) -> Bool {
        narration.source == .download && listening.isAvailable && listening.timing.hasTiming(ref.book)
            && !narration.isOnDevice(ref.book)
    }
}
