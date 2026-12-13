import Foundation

public enum BibleStoreError: Error, CustomStringConvertible, Equatable {
    case missingIndex(URL)
    case unreadable(file: String, reason: String)
    case unknownBook(String)

    public var description: String {
        switch self {
        case .missingIndex(let url): "bible-index.json not found in \(url.path)"
        case .unreadable(let file, let reason): "Could not read \(file): \(reason)"
        case .unknownBook(let id): "Unknown book id \(id)"
        }
    }
}

/// Read-only access to the bundled text and notes. Loads `bible-index.json` at init and each
/// book's text and notes on first use. Notes stay cached; of the texts only the most recently
/// used few are kept (`textCacheLimit`), so reading through the whole Bible does not hold all 66
/// books in memory. Safe to use from any thread.
public final class BibleStore: Sendable {
    public let directory: URL?
    public let edition: String
    public let source: String
    /// The books in canonical order.
    public let books: [BookInfo]
    /// Whether this copy carries the Geneva marginal notes. A build made without the notes
    /// files (the App Store build) reads false, and every notes control and credit is hidden.
    public let hasNotes: Bool
    /// The text's language code, or nil for the English app's own data.
    public let language: String?
    /// How search folds letters in this edition.
    public let searchFold: SearchFold
    /// Whether this edition has a "Modern letters" spelling to switch to (the 1599 English does).
    public let hasModernLetters: Bool
    /// Words typed before a numbered book, if the edition gives its own.
    public let ordinals: [String: String]?
    /// Chapters whose text is another translation's (`BibleIndex.chapterEditions`).
    public let chapterEditions: [String: String]

    private let booksByID: [String: BookInfo]
    private let positions: [String: Int]
    private let cache = Locked(Cache())

    /// How many book texts loaded from files are kept: the book being read and its neighbours,
    /// the book being listened to, and a few more for lists that quote verses from several books.
    static let textCacheLimit = 8

    private struct Cache {
        var texts: [String: BookText] = [:]
        /// IDs of the texts loaded from files, least recently used first. Texts handed to the
        /// in-memory initialiser are not listed here, so they are never dropped.
        var recent: [String] = []
        var notes: [String: BookNotes] = [:]

        /// The cached text, marked as just used.
        mutating func text(_ id: String) -> BookText? {
            guard let text = texts[id] else { return nil }
            if recent.last != id, let i = recent.firstIndex(of: id) {
                recent.remove(at: i)
                recent.append(id)
            }
            return text
        }

        /// Caches a text loaded from a file and drops the least recently used past `limit`.
        mutating func keep(_ text: BookText, id: String, limit: Int) {
            texts[id] = text
            recent.append(id)
            while recent.count > limit { texts[recent.removeFirst()] = nil }
        }
    }

    /// IDs of the file-loaded texts now cached, least recently used first (for tests).
    var cachedTextIDs: [String] { cache.withLock { $0.recent } }

    /// Opens a directory holding the files in docs/DATA_FORMAT.md.
    public init(directory: URL) throws {
        let indexURL = directory.appendingPathComponent("bible-index.json")
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            throw BibleStoreError.missingIndex(directory)
        }
        let index: BibleIndex = try Self.decode(indexURL)
        // Book files load lazily and a failure there reads as an empty chapter, so check that
        // every one is present now and let a missing file reach the load-error screen.
        for book in index.books {
            let name = "bible-\(book.id).json"
            guard FileManager.default.isReadableFile(atPath: directory.appendingPathComponent(name).path) else {
                throw BibleStoreError.unreadable(file: name, reason: "missing from the bundle")
            }
        }
        self.directory = directory
        self.edition = index.edition
        self.chapterEditions = index.chapterEditions ?? [:]
        self.source = index.source
        self.books = index.books.sorted { $0.ordinal < $1.ordinal }
        (self.language, self.searchFold, self.hasModernLetters, self.ordinals) = Self.traits(index)
        self.hasNotes = index.books.contains {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent("notes-\($0.id).json").path)
        }
        (self.booksByID, self.positions) = Self.lookups(self.books)
    }

    /// The translation a chapter's text actually is: the edition, unless the index names another for
    /// that chapter or its book (a source that fills a gap with another translation).
    public func edition(for chapter: ChapterRef) -> String {
        chapterEditions["\(chapter.book) \(chapter.chapter)"] ?? chapterEditions[chapter.book] ?? edition
    }

    /// An in-memory store (previews, tests). Books without text read as empty.
    public init(index: BibleIndex, texts: [BookText], notes: [BookNotes] = []) {
        self.directory = nil
        self.edition = index.edition
        self.chapterEditions = index.chapterEditions ?? [:]
        self.source = index.source
        self.books = index.books.sorted { $0.ordinal < $1.ordinal }
        (self.language, self.searchFold, self.hasModernLetters, self.ordinals) = Self.traits(index)
        self.hasNotes = !notes.isEmpty
        (self.booksByID, self.positions) = Self.lookups(self.books)
        cache.withLock { cache in
            for t in texts { cache.texts[t.id] = t }
            for n in notes { cache.notes[n.id] = n }
        }
    }

    private static func traits(_ index: BibleIndex) -> (String?, SearchFold, Bool, [String: String]?) {
        (index.language, index.searchFold == "accents" ? .accents : .oldLetters,
         index.modernLetters ?? true, index.ordinals)
    }

    private static func lookups(_ books: [BookInfo]) -> ([String: BookInfo], [String: Int]) {
        var byID: [String: BookInfo] = [:]
        var pos: [String: Int] = [:]
        for (i, b) in books.enumerated() {
            byID[b.id] = b
            pos[b.id] = i
        }
        return (byID, pos)
    }

    private static func decode<T: Decodable>(_ url: URL) throws -> T {
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw BibleStoreError.unreadable(file: url.lastPathComponent, reason: "\(error)")
        }
    }

    // MARK: Books

    public func book(_ id: String) -> BookInfo? { booksByID[id] }

    public var oldTestament: [BookInfo] { books.filter { $0.testament == .old } }
    public var newTestament: [BookInfo] { books.filter { $0.testament == .new } }

    public var firstChapter: ChapterRef? { books.first.map { ChapterRef(book: $0.id, chapter: 1) } }
    public var lastChapter: ChapterRef? {
        books.last.map { ChapterRef(book: $0.id, chapter: $0.chapterCount) }
    }

    /// True when the book and chapter exist in the index.
    public func contains(_ chapter: ChapterRef) -> Bool {
        guard let b = booksByID[chapter.book] else { return false }
        return chapter.chapter >= 1 && chapter.chapter <= b.chapterCount
    }

    /// Loads (or returns the cached) text of a book.
    public func text(of bookID: String) throws -> BookText {
        if let cached = cache.withLock({ $0.text(bookID) }) { return cached }
        guard booksByID[bookID] != nil else { throw BibleStoreError.unknownBook(bookID) }
        guard let directory else { return BookText(id: bookID, chapters: []) }
        // Decoded outside the lock so readers of other books are not held up.
        let text: BookText = try Self.decode(directory.appendingPathComponent("bible-\(bookID).json"))
        return cache.withLock { cache in
            if let existing = cache.text(bookID) { return existing }
            cache.keep(text, id: bookID, limit: Self.textCacheLimit)
            return text
        }
    }

    /// Loads (or returns the cached) notes of a book. A missing notes file reads as no notes.
    public func notes(of bookID: String) throws -> BookNotes {
        if let cached = cache.withLock({ $0.notes[bookID] }) { return cached }
        guard booksByID[bookID] != nil else { throw BibleStoreError.unknownBook(bookID) }
        let url = directory?.appendingPathComponent("notes-\(bookID).json")
        let notes: BookNotes
        if let url, FileManager.default.fileExists(atPath: url.path) {
            notes = try Self.decode(url)
        } else {
            notes = BookNotes(id: bookID)
        }
        return cache.withLock { cache in
            if let existing = cache.notes[bookID] { return existing }
            cache.notes[bookID] = notes
            return notes
        }
    }

    /// The chapter's verses, or nil if the chapter does not exist or its file cannot be read.
    public func chapter(_ ref: ChapterRef) -> Chapter? {
        guard contains(ref) else { return nil }
        return (try? text(of: ref.book))?.chapter(ref.chapter)
    }

    public func chapter(book: String, chapter: Int) -> Chapter? {
        self.chapter(ChapterRef(book: book, chapter: chapter))
    }

    public func verse(_ ref: VerseRef) -> Verse? { chapter(ref.chapterRef)?.verse(ref.verse) }

    /// Notes of a chapter keyed by verse number (empty when none).
    public func notes(for chapter: ChapterRef) -> [Int: [Note]] {
        guard contains(chapter) else { return [:] }
        return (try? notes(of: chapter.book))?.notes(chapter: chapter.chapter) ?? [:]
    }

    public func notes(for ref: VerseRef) -> [Note] { notes(for: ref.chapterRef)[ref.verse] ?? [] }

    /// The book's introductory Argument, if the notes give one.
    public func argument(of bookID: String) -> String? { (try? notes(of: bookID))?.argument }

    /// Loads every book's text. Call off the main actor. The caller holds what it is given; the
    /// store itself keeps only the last few.
    public func loadAllTexts() throws -> [BookText] {
        try books.map { try text(of: $0.id) }
    }

    /// Contents of ATTRIBUTION.txt, if present.
    public func attribution() -> String? {
        guard let url = directory?.appendingPathComponent("ATTRIBUTION.txt") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Navigation

    /// The chapter after this one, crossing into the next book. nil after the last chapter.
    public func nextChapter(after ref: ChapterRef) -> ChapterRef? {
        guard let i = positions[ref.book] else { return nil }
        if ref.chapter < books[i].chapterCount { return ChapterRef(book: ref.book, chapter: ref.chapter + 1) }
        guard i + 1 < books.count else { return nil }
        return ChapterRef(book: books[i + 1].id, chapter: 1)
    }

    /// The chapter before this one, crossing into the previous book. nil before the first.
    public func previousChapter(before ref: ChapterRef) -> ChapterRef? {
        guard let i = positions[ref.book] else { return nil }
        if ref.chapter > 1 { return ChapterRef(book: ref.book, chapter: min(ref.chapter - 1, books[i].chapterCount)) }
        guard i > 0 else { return nil }
        return ChapterRef(book: books[i - 1].id, chapter: books[i - 1].chapterCount)
    }

    /// Next chapter, staying on the last chapter at the end of the Bible.
    public func clampedNextChapter(after ref: ChapterRef) -> ChapterRef { nextChapter(after: ref) ?? ref }
    /// Previous chapter, staying on the first chapter at the start of the Bible.
    public func clampedPreviousChapter(before ref: ChapterRef) -> ChapterRef { previousChapter(before: ref) ?? ref }

    /// The first verse that exists in a chapter (verse numbers may skip).
    public func firstVerse(of chapter: ChapterRef) -> VerseRef {
        VerseRef(book: chapter.book, chapter: chapter.chapter, verse: self.chapter(chapter)?.verses.first?.n ?? 1)
    }

    public func lastVerse(of chapter: ChapterRef) -> VerseRef {
        let fallback = book(chapter.book)?.verseCounts[safe: chapter.chapter - 1] ?? 1
        return VerseRef(book: chapter.book, chapter: chapter.chapter,
                        verse: self.chapter(chapter)?.verses.last?.n ?? fallback)
    }

    /// The verse after this one, crossing chapters and books. nil after Revelation's last verse.
    public func nextVerse(after ref: VerseRef) -> VerseRef? {
        if let ch = chapter(ref.chapterRef), let next = ch.verses.first(where: { $0.n > ref.verse }) {
            return VerseRef(book: ref.book, chapter: ref.chapter, verse: next.n)
        }
        return nextChapter(after: ref.chapterRef).map(firstVerse(of:))
    }

    /// The verse before this one, crossing chapters and books. nil before Genesis 1:1.
    public func previousVerse(before ref: VerseRef) -> VerseRef? {
        if let ch = chapter(ref.chapterRef), let prev = ch.verses.last(where: { $0.n < ref.verse }) {
            return VerseRef(book: ref.book, chapter: ref.chapter, verse: prev.n)
        }
        return previousChapter(before: ref.chapterRef).map(lastVerse(of:))
    }

    /// The nearest real verse to `ref`: the verse itself, else the next one in its chapter,
    /// else the chapter's last verse. Chapters outside the index clamp to the ends.
    public func resolve(_ ref: VerseRef) -> VerseRef {
        guard let book = book(ref.book) else { return firstChapter.map(firstVerse(of:)) ?? ref }
        let chapterNumber = min(max(ref.chapter, 1), book.chapterCount)
        let chapterRef = ChapterRef(book: ref.book, chapter: chapterNumber)
        guard let ch = chapter(chapterRef), !ch.verses.isEmpty else {
            return VerseRef(book: ref.book, chapter: chapterNumber, verse: max(ref.verse, 1))
        }
        let n = ch.verses.first(where: { $0.n >= ref.verse })?.n ?? ch.verses[ch.verses.count - 1].n
        return VerseRef(book: ref.book, chapter: chapterNumber, verse: n)
    }

    // MARK: Formatting

    /// "Genesis 1:3" (full) or "Gen 1:3" (short).
    public func format(_ ref: VerseRef, style: ReferenceStyle = .full) -> String {
        book(ref.book)?.format(ref, style: style) ?? ref.description
    }

    /// "Genesis 1", "Psalm 23", "Gen 1".
    public func format(_ chapter: ChapterRef, style: ReferenceStyle = .full) -> String {
        book(chapter.book)?.format(chapter: chapter.chapter, style: style) ?? chapter.description
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
