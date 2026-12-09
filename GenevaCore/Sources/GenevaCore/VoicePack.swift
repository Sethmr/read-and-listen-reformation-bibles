import Foundation

// The voice pack: per-book word timings (`timing-<ID>.json`, docs/DATA_FORMAT.md "Voice pack")
// and the audio files they describe. Nothing here plays audio; `ListeningModel` does that
// through `AudioPlaying`.

public enum TimingStoreError: Error, CustomStringConvertible, Equatable {
    /// The book has no timing file, so it cannot be listened to.
    case noTiming(book: String)
    case unreadable(file: String, reason: String)

    public var description: String {
        switch self {
        case .noTiming(let book): "No voice timing for \(book)"
        case .unreadable(let file, let reason): "Could not read \(file): \(reason)"
        }
    }
}

/// One verse in a track: where to seek to start it and when each of its words is spoken.
/// Encoded as the array `[chapter, verse, startMs, [start0, end0, start1, end1, ...]]`.
public struct VerseTiming: Codable, Sendable, Hashable {
    public let chapter: Int
    public let verse: Int
    /// Where to seek to start at this verse (track time, ms).
    public let startMs: Int
    /// Flat `start, end` pairs, one pair per word of the verse (split on single spaces).
    public let wordTimes: [Int]

    public init(chapter: Int, verse: Int, startMs: Int, wordTimes: [Int]) {
        self.chapter = chapter
        self.verse = verse
        self.startMs = startMs
        self.wordTimes = wordTimes
    }

    public var wordCount: Int { wordTimes.count / 2 }
    public func wordStartMs(_ word: Int) -> Int { wordTimes[2 * word] }
    public func wordEndMs(_ word: Int) -> Int { wordTimes[2 * word + 1] }

    /// The last word whose start is at or before `ms`, or nil before the first word.
    /// Between two words the earlier one stays current.
    public func word(atMs ms: Int) -> Int? {
        var low = 0, high = wordCount // first word starting after ms
        while low < high {
            let mid = (low + high) / 2
            if wordStartMs(mid) <= ms { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        chapter = try c.decode(Int.self)
        verse = try c.decode(Int.self)
        startMs = try c.decode(Int.self)
        let times = try c.decode([Int].self)
        // An odd count would make the last word's end unreadable; drop the stray value.
        wordTimes = times.count.isMultiple(of: 2) ? times : Array(times.dropLast())
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(chapter)
        try c.encode(verse)
        try c.encode(startMs)
        try c.encode(wordTimes)
    }
}

/// One audio file and the verses it holds, in reading order.
public struct TrackTiming: Codable, Sendable, Hashable {
    /// Audio file name without its extension (`GEN-001` for `GEN-001.m4a`).
    public let file: String
    /// Length of the audio in ms.
    public let ms: Int
    public let verses: [VerseTiming]

    public init(file: String, ms: Int, verses: [VerseTiming]) {
        self.file = file
        self.ms = ms
        self.verses = verses
    }
}

/// `timing-<ID>.json`.
public struct BookTiming: Codable, Sendable, Hashable {
    public let id: String
    public let voice: String
    public let tracks: [TrackTiming]

    public init(id: String, voice: String, tracks: [TrackTiming]) {
        self.id = id
        self.voice = voice
        self.tracks = tracks
    }
}

/// Names a track: its book and its index in that book's `tracks`. Ordered in listening order.
public struct TrackID: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let book: String
    public let index: Int

    public init(book: String, index: Int) {
        self.book = book
        self.index = index
    }

    public static func < (a: TrackID, b: TrackID) -> Bool {
        let oa = Canon.ordinal(of: a.book), ob = Canon.ordinal(of: b.book)
        return oa != ob ? oa < ob : a.index < b.index
    }

    public var description: String { "\(book) track \(index)" }
}

/// A track with its address.
public struct VoiceTrack: Sendable, Hashable {
    public let id: TrackID
    /// Audio file name without extension: `Bundle.main.url(forResource: file, withExtension: "m4a")`.
    public let file: String
    public let durationMs: Int
    public let verses: [VerseTiming]

    public func ref(at verseIndex: Int) -> VerseRef {
        let v = verses[verseIndex]
        return VerseRef(book: id.book, chapter: v.chapter, verse: v.verse)
    }

    public var firstVerse: VerseRef? { verses.isEmpty ? nil : ref(at: 0) }
    public var lastVerse: VerseRef? { verses.isEmpty ? nil : ref(at: verses.count - 1) }
}

/// Where a verse is in the voice pack.
public struct VerseLocation: Sendable, Hashable {
    public let track: TrackID
    /// Audio file name without extension.
    public let file: String
    /// Length of that track in ms.
    public let trackMs: Int
    /// Where to seek to start the verse.
    public let startMs: Int
    /// Index of the verse in the track's `verses`.
    public let verseIndex: Int
}

/// What is being spoken at a moment of a track.
public struct SpokenPosition: Sendable, Hashable {
    public let verse: VerseRef
    public let verseIndex: Int
    /// The word being spoken (0-based, same split as the text). nil only before the first word
    /// of a track's first verse (the spoken heading), or in a verse that has no words.
    public let word: Int?
}

/// Reads `timing-<ID>.json` files from the Bible data directory, one book at a time on first
/// use, and keeps the few used most recently (`cachedBookLimit`); a book dropped from memory
/// is read again when it is next asked for. Safe to use from any thread; lookups are
/// synchronous.
public final class TimingStore: Sendable {
    /// How many books read from files stay in memory. A session needs two (the book being
    /// heard and, near its end, the next one); the third is for a book being read meanwhile.
    static let cachedBookLimit = 3

    public let directory: URL?
    /// Book ids in listening (canonical) order.
    public let bookIDs: [String]
    /// The books that have a timing file. Listening is offered only for these.
    public let booksWithTiming: Set<String>

    private let positions: [String: Int]
    private let cache = Locked(Cache())

    /// The loaded books. Listening through the whole Bible would otherwise leave all 66 timing
    /// files in memory.
    private struct Cache: Sendable {
        var books: [String: LoadedBook] = [:]
        /// The books that came from files and so can be dropped, least recently used first.
        /// Books handed to the in-memory initialiser are not listed and are never dropped.
        var recent: [String] = []

        /// The book if it is loaded, marked as the most recently used.
        mutating func use(_ id: String) -> LoadedBook? {
            guard let book = books[id] else { return nil }
            if recent.last != id, let at = recent.firstIndex(of: id) {
                recent.remove(at: at)
                recent.append(id)
            }
            return book
        }

        /// Keeps a book just read from its file and drops the least recently used past `limit`.
        mutating func insert(_ book: LoadedBook, id: String, limit: Int) -> LoadedBook {
            if let existing = use(id) { return existing }
            books[id] = book
            recent.append(id)
            while recent.count > max(limit, 1) { books[recent.removeFirst()] = nil }
            return book
        }
    }

    private struct LoadedBook: Sendable {
        let timing: BookTiming
        /// (track index, verse index) for each verse, keyed by verse.
        let slots: [VerseRef: Slot]
    }

    private struct Slot: Sendable, Hashable {
        let track: Int
        let verse: Int
    }

    /// Timing files in `directory` for the given books (canonical order).
    public init(directory: URL?, bookIDs: [String]) {
        self.directory = directory
        self.bookIDs = bookIDs
        self.positions = Dictionary(uniqueKeysWithValues: bookIDs.enumerated().map { ($0.element, $0.offset) })
        if let directory {
            booksWithTiming = Set(bookIDs.filter {
                FileManager.default.isReadableFile(atPath: directory.appendingPathComponent("timing-\($0).json").path)
            })
        } else {
            booksWithTiming = []
        }
    }

    /// The timing files beside a store's Bible data. An in-memory store has none.
    public convenience init(store: BibleStore) {
        self.init(directory: store.directory, bookIDs: store.books.map(\.id))
    }

    /// In memory (tests, previews).
    public init(bookIDs: [String], timings: [BookTiming]) {
        self.directory = nil
        self.bookIDs = bookIDs
        self.positions = Dictionary(uniqueKeysWithValues: bookIDs.enumerated().map { ($0.element, $0.offset) })
        let known = Set(bookIDs)
        self.booksWithTiming = Set(timings.map(\.id).filter { known.contains($0) })
        cache.withLock { cache in
            for t in timings where known.contains(t.id) { cache.books[t.id] = Self.index(t) }
        }
    }

    /// No voice at all (an empty store, or the pack is not bundled).
    public static let empty = TimingStore(bookIDs: [], timings: [])

    /// True when at least one book can be listened to.
    public var isAvailable: Bool { !booksWithTiming.isEmpty }

    /// True when the book has a timing file. Cheap: does not load it.
    public func hasTiming(_ bookID: String) -> Bool { booksWithTiming.contains(bookID) }

    /// The next book after this one that has a timing file. Cheap: does not load anything.
    public func nextBookWithTiming(after bookID: String) -> String? {
        guard let p = positions[bookID] else { return nil }
        return bookIDs[(p + 1)...].first { booksWithTiming.contains($0) }
    }

    /// True when the track is the last of its book. Loads that book if needed.
    public func isLastTrackOfBook(_ id: TrackID) -> Bool {
        guard let count = book(id.book)?.timing.tracks.count else { return false }
        return id.index == count - 1
    }

    // MARK: Loading

    /// Loads (or returns the cached) timing of a book. Throws `.noTiming` when the book has no
    /// timing file.
    public func timing(of bookID: String) throws -> BookTiming { try loaded(bookID).timing }

    /// Loads a book now, so a later lookup on the main actor does not wait for it. Errors are ignored.
    public func preload(_ bookID: String) { _ = try? loaded(bookID) }

    /// The books in memory now (tests).
    var loadedBookIDs: Set<String> { cache.withLock { Set($0.books.keys) } }

    private func loaded(_ bookID: String) throws -> LoadedBook {
        if let cached = cache.withLock({ $0.use(bookID) }) { return cached }
        guard booksWithTiming.contains(bookID), let directory else { throw TimingStoreError.noTiming(book: bookID) }
        let name = "timing-\(bookID).json"
        let timing: BookTiming
        do {
            timing = try JSONDecoder().decode(BookTiming.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
        } catch {
            throw TimingStoreError.unreadable(file: name, reason: "\(error)")
        }
        // Decoded and indexed outside the lock so lookups in other books are not held up.
        let book = Self.index(timing)
        return cache.withLock { $0.insert(book, id: bookID, limit: Self.cachedBookLimit) }
    }

    private static func index(_ timing: BookTiming) -> LoadedBook {
        var slots: [VerseRef: Slot] = [:]
        for (t, track) in timing.tracks.enumerated() {
            for (v, verse) in track.verses.enumerated() {
                let ref = VerseRef(book: timing.id, chapter: verse.chapter, verse: verse.verse)
                if slots[ref] == nil { slots[ref] = Slot(track: t, verse: v) }
            }
        }
        return LoadedBook(timing: timing, slots: slots)
    }

    private func book(_ id: String) -> LoadedBook? { try? loaded(id) }

    // MARK: Tracks

    public func track(_ id: TrackID) -> VoiceTrack? {
        guard let book = book(id.book), let t = book.timing.tracks[safe: id.index] else { return nil }
        return VoiceTrack(id: id, file: t.file, durationMs: t.ms, verses: t.verses)
    }

    /// The first track of the first book that has a voice.
    public var firstTrack: TrackID? { firstTrack(fromBookAt: 0, step: 1) }
    /// The last track of the last book that has a voice.
    public var lastTrack: TrackID? { firstTrack(fromBookAt: bookIDs.count - 1, step: -1) }

    /// The track after this one, crossing into the next book with a voice. nil after the last.
    public func track(after id: TrackID) -> TrackID? {
        if let book = book(id.book), id.index + 1 < book.timing.tracks.count {
            return TrackID(book: id.book, index: id.index + 1)
        }
        guard let p = positions[id.book] else { return nil }
        return firstTrack(fromBookAt: p + 1, step: 1)
    }

    /// The track before this one, crossing into the previous book with a voice. nil before the first.
    public func track(before id: TrackID) -> TrackID? {
        if id.index > 0, let book = book(id.book), id.index - 1 < book.timing.tracks.count {
            return TrackID(book: id.book, index: id.index - 1)
        }
        guard let p = positions[id.book] else { return nil }
        return firstTrack(fromBookAt: p - 1, step: -1)
    }

    /// Walking from book position `start` by `step`, the first track (step 1) or last track
    /// (step -1) of the first book that has any.
    private func firstTrack(fromBookAt start: Int, step: Int) -> TrackID? {
        var p = start
        while p >= 0, p < bookIDs.count {
            let id = bookIDs[p]
            if booksWithTiming.contains(id), let count = book(id)?.timing.tracks.count, count > 0 {
                return TrackID(book: id, index: step > 0 ? 0 : count - 1)
            }
            p += step
        }
        return nil
    }

    // MARK: Verses

    /// Where a verse is, or nil when its book has no voice or the verse is not in it.
    public func locate(_ ref: VerseRef) -> VerseLocation? {
        guard let book = book(ref.book), let slot = book.slots[ref] else { return nil }
        let track = book.timing.tracks[slot.track]
        return VerseLocation(track: TrackID(book: ref.book, index: slot.track), file: track.file,
                             trackMs: track.ms, startMs: track.verses[slot.verse].startMs, verseIndex: slot.verse)
    }

    /// The verse's timing, or nil when it has none.
    public func timing(of ref: VerseRef) -> VerseTiming? {
        guard let book = book(ref.book), let slot = book.slots[ref] else { return nil }
        return book.timing.tracks[slot.track].verses[slot.verse]
    }

    /// When word `word` (0-based) of a verse starts, in its track's time.
    public func wordStartMs(_ ref: VerseRef, word: Int) -> Int? {
        guard let v = timing(of: ref), word >= 0, word < v.wordCount else { return nil }
        return v.wordStartMs(word)
    }

    /// What is spoken at `ms` in a track: the last word started. A verse's `startMs` is a
    /// little before its first word, and through that silence the answer is still the verse
    /// before, on its last word, so the mark never blinks off between verses
    /// (docs/DATA_FORMAT.md: "the highlight stays on the last word spoken"). Before the first
    /// word of the track's first verse (the spoken heading) it is that verse with no word.
    /// nil only for an unknown or empty track.
    public func position(in id: TrackID, atMs ms: Int) -> SpokenPosition? {
        guard let book = book(id.book), let track = book.timing.tracks[safe: id.index], !track.verses.isEmpty else {
            return nil
        }
        var low = 0, high = track.verses.count // first verse starting after ms
        while low < high {
            let mid = (low + high) / 2
            if track.verses[mid].startMs <= ms { low = mid + 1 } else { high = mid }
        }
        let index = max(low - 1, 0)
        let verse = track.verses[index]
        if index > 0, ms < (verse.wordTimes.first ?? verse.startMs) {
            let previous = track.verses[index - 1]
            if let word = previous.word(atMs: ms) {
                return SpokenPosition(verse: VerseRef(book: id.book, chapter: previous.chapter, verse: previous.verse),
                                      verseIndex: index - 1, word: word)
            }
        }
        return SpokenPosition(verse: VerseRef(book: id.book, chapter: verse.chapter, verse: verse.verse),
                              verseIndex: index, word: verse.word(atMs: ms))
    }

    /// The verse after this one in listening order, crossing tracks and books. nil after the
    /// last verse of the voice, or when `ref` has no voice.
    public func verse(after ref: VerseRef) -> VerseRef? {
        guard let loc = locate(ref), let track = track(loc.track) else { return nil }
        if loc.verseIndex + 1 < track.verses.count { return track.ref(at: loc.verseIndex + 1) }
        var next = self.track(after: loc.track)
        while let id = next {
            if let first = self.track(id)?.firstVerse { return first }
            next = self.track(after: id)
        }
        return nil
    }

    /// The verse before this one in listening order. nil before the first verse of the voice.
    public func verse(before ref: VerseRef) -> VerseRef? {
        guard let loc = locate(ref), let track = track(loc.track) else { return nil }
        if loc.verseIndex > 0 { return track.ref(at: loc.verseIndex - 1) }
        var previous = self.track(before: loc.track)
        while let id = previous {
            if let last = self.track(id)?.lastVerse { return last }
            previous = self.track(before: id)
        }
        return nil
    }

    /// The first verse, in listening order, of the chapter holding `ref`.
    public func chapterStart(containing ref: VerseRef) -> VerseRef? {
        guard locate(ref) != nil else { return nil }
        var start = ref
        while let previous = verse(before: start), previous.chapterRef == ref.chapterRef { start = previous }
        return start
    }

    /// The first verse of the next chapter in listening order, or nil in the last chapter.
    public func nextChapterStart(after ref: VerseRef) -> VerseRef? {
        var v = ref
        while let next = verse(after: v) {
            if next.chapterRef != ref.chapterRef { return next }
            v = next
        }
        return nil
    }

    /// The first verse of the chapter before the one holding `ref`, or nil in the first chapter.
    public func previousChapterStart(before ref: VerseRef) -> VerseRef? {
        guard let start = chapterStart(containing: ref), let previous = verse(before: start) else { return nil }
        return chapterStart(containing: previous)
    }
}
