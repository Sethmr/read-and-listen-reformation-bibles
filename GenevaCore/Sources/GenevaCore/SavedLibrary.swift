import Foundation

public struct Bookmark: Codable, Sendable, Hashable, Identifiable {
    public let ref: VerseRef
    public let date: Date
    public var id: VerseRef { ref }
    public init(ref: VerseRef, date: Date = .now) {
        self.ref = ref
        self.date = date
    }
}

public struct Highlight: Codable, Sendable, Hashable, Identifiable {
    public let ref: VerseRef
    public let color: HighlightColor
    public let date: Date
    public var id: VerseRef { ref }
    public init(ref: VerseRef, color: HighlightColor, date: Date = .now) {
        self.ref = ref
        self.color = color
        self.date = date
    }
}

/// A reader's own note on one verse (not a Geneva note). Plain text, kept as typed.
public struct PersonalNote: Codable, Sendable, Hashable, Identifiable {
    public let ref: VerseRef
    public let text: String
    public let created: Date
    public let modified: Date
    public var id: VerseRef { ref }
    public init(ref: VerseRef, text: String, created: Date = .now, modified: Date? = nil) {
        self.ref = ref
        self.text = text
        self.created = created
        self.modified = modified ?? created
    }
}

public enum NoteOrder: String, Sendable, CaseIterable, Identifiable {
    case bibleOrder, newestFirst
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .bibleOrder: phrase("Bible order")
        case .newestFirst: phrase("Newest first")
        }
    }
}

/// A place read, one entry per chapter, newest first.
public struct HistoryEntry: Codable, Sendable, Hashable, Identifiable {
    public let ref: VerseRef
    public let date: Date
    public var id: ChapterRef { ref.chapterRef }
    public init(ref: VerseRef, date: Date = .now) {
        self.ref = ref
        self.date = date
    }
}

/// A bookmark, highlight or note the reader took away, and when. Kept so that another copy of
/// the library (the one in the reader's iCloud) does not bring the item back when the two are merged.
public struct Removal: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable { case bookmark, highlight, note }
    public let kind: Kind
    public let ref: VerseRef
    public let date: Date
    public init(kind: Kind, ref: VerseRef, date: Date = .now) {
        self.kind = kind
        self.ref = ref
        self.date = date
    }
}

/// Bookmarks, highlights, personal notes and history. A value type; `AppModel` owns the live
/// copy and saves it. Schema 2 added `notes`; a schema 1 file loads with no notes. Schema 3
/// added `removals`; an older file loads with none.
public struct SavedLibrary: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 3
    public static let fileName = "library.json"
    public static let historyLimit = 100
    public static let removalLimit = 5000

    public var schemaVersion = SavedLibrary.currentSchemaVersion
    /// Newest first.
    public private(set) var bookmarks: [Bookmark] = []
    /// Canonical order.
    public private(set) var highlights: [Highlight] = []
    /// Newest first, one per chapter.
    public private(set) var history: [HistoryEntry] = []
    /// Personal notes, canonical order, at most one per verse.
    public private(set) var notes: [PersonalNote] = []
    /// What was taken away, newest first, one per kind and verse. See `Removal`.
    public private(set) var removals: [Removal] = []

    public init() {}

    // MARK: Bookmarks

    public func isBookmarked(_ ref: VerseRef) -> Bool { bookmarks.contains { $0.ref == ref } }

    public mutating func addBookmark(_ ref: VerseRef, date: Date = .now) {
        guard !isBookmarked(ref) else { return }
        bookmarks.insert(Bookmark(ref: ref, date: date), at: 0)
        forgetRemoval(.bookmark, ref)
    }

    public mutating func removeBookmark(_ ref: VerseRef, date: Date = .now) {
        guard isBookmarked(ref) else { return }
        bookmarks.removeAll { $0.ref == ref }
        recordRemoval(.bookmark, ref, date)
    }

    // MARK: Highlights

    public func highlightColor(for ref: VerseRef) -> HighlightColor? {
        highlights.first { $0.ref == ref }?.color
    }

    public mutating func setHighlight(_ color: HighlightColor, for ref: VerseRef, date: Date = .now) {
        highlights.removeAll { $0.ref == ref }
        let index = highlights.firstIndex { $0.ref > ref } ?? highlights.endIndex
        highlights.insert(Highlight(ref: ref, color: color, date: date), at: index)
        forgetRemoval(.highlight, ref)
    }

    public mutating func removeHighlight(_ ref: VerseRef, date: Date = .now) {
        guard highlights.contains(where: { $0.ref == ref }) else { return }
        highlights.removeAll { $0.ref == ref }
        recordRemoval(.highlight, ref, date)
    }

    /// Verse number -> colour for one chapter.
    public func highlights(in chapter: ChapterRef) -> [Int: HighlightColor] {
        var result: [Int: HighlightColor] = [:]
        for h in highlights where h.ref.chapterRef == chapter { result[h.ref.verse] = h.color }
        return result
    }

    // MARK: Personal notes

    public func note(for ref: VerseRef) -> PersonalNote? { notes.first { $0.ref == ref } }

    /// Sets the note's text. Text that is empty or only whitespace deletes the note. Keeps the
    /// creation date of an existing note.
    public mutating func setNote(_ text: String, for ref: VerseRef, date: Date = .now) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            removeNote(ref, date: date)
            return
        }
        if let i = notes.firstIndex(where: { $0.ref == ref }) {
            guard notes[i].text != text else { return }
            notes[i] = PersonalNote(ref: ref, text: text, created: notes[i].created, modified: date)
        } else {
            let index = notes.firstIndex { $0.ref > ref } ?? notes.endIndex
            notes.insert(PersonalNote(ref: ref, text: text, created: date), at: index)
        }
        forgetRemoval(.note, ref)
    }

    public mutating func removeNote(_ ref: VerseRef, date: Date = .now) {
        guard notes.contains(where: { $0.ref == ref }) else { return }
        notes.removeAll { $0.ref == ref }
        recordRemoval(.note, ref, date)
    }

    /// Newest first sorts by last edit.
    public func notes(order: NoteOrder) -> [PersonalNote] {
        switch order {
        case .bibleOrder: notes
        case .newestFirst: notes.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.ref < $1.ref }
        }
    }

    /// Notes whose text contains `query`, ignoring case and diacritics. An empty query matches all.
    public func searchNotes(_ query: String, order: NoteOrder = .bibleOrder) -> [PersonalNote] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = notes(order: order)
        guard !q.isEmpty else { return all }
        return all.filter { $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Verse numbers in a chapter that carry a note.
    public func notedVerses(in chapter: ChapterRef) -> Set<Int> {
        Set(notes.lazy.filter { $0.ref.chapterRef == chapter }.map(\.ref.verse))
    }

    // MARK: History

    public mutating func recordVisit(_ ref: VerseRef, date: Date = .now) {
        history.removeAll { $0.ref.chapterRef == ref.chapterRef }
        history.insert(HistoryEntry(ref: ref, date: date), at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
    }

    public mutating func clearHistory() { history.removeAll() }

    // MARK: Removals and merging

    private mutating func forgetRemoval(_ kind: Removal.Kind, _ ref: VerseRef) {
        removals.removeAll { $0.kind == kind && $0.ref == ref }
    }

    private mutating func recordRemoval(_ kind: Removal.Kind, _ ref: VerseRef, _ date: Date) {
        forgetRemoval(kind, ref)
        removals.append(Removal(kind: kind, ref: ref, date: date))
        orderRemovals()
    }

    /// One fixed order (newest first, then kind and verse), so two equal sets compare equal.
    private mutating func orderRemovals() {
        removals.sort { $0.date != $1.date ? $0.date > $1.date : ($0.kind.rawValue, $0.ref) < ($1.kind.rawValue, $1.ref) }
        if removals.count > Self.removalLimit { removals.removeLast(removals.count - Self.removalLimit) }
    }

    /// The part of the library that is kept in the reader's iCloud: everything but the history.
    public var synced: SyncedLibrary {
        SyncedLibrary(bookmarks: bookmarks, highlights: highlights, notes: notes, removals: removals)
    }

    /// Folds another copy of the library into this one, so that nothing either copy holds is
    /// lost. For each verse the newer bookmark, highlight or note wins; an item is dropped only
    /// when it was removed at or after its own date. The result does not depend on which copy
    /// is merged into which, so two devices always end on the same library. History is untouched.
    /// Returns true when this library changed.
    @discardableResult
    public mutating func merge(_ other: SyncedLibrary) -> Bool {
        let before = synced
        var gone: [Removal.Kind: [VerseRef: Date]] = [:]
        for removal in removals + other.removals {
            gone[removal.kind, default: [:]][removal.ref] = max(gone[removal.kind]?[removal.ref] ?? .distantPast, removal.date)
        }
        /// Newest wins; on the same date the larger `tie` wins, so both sides choose alike.
        func fold<Item>(_ mine: [Item], _ theirs: [Item], kind: Removal.Kind, ref: (Item) -> VerseRef,
                        date: (Item) -> Date, tie: (Item) -> String) -> [Item] {
            var best: [VerseRef: Item] = [:]
            for item in mine + theirs {
                if let held = best[ref(item)] {
                    let newer = date(item) != date(held) ? date(item) > date(held) : tie(item) > tie(held)
                    if newer { best[ref(item)] = item }
                } else {
                    best[ref(item)] = item
                }
            }
            for (verse, item) in best {
                if let removed = gone[kind]?[verse], removed >= date(item) {
                    best[verse] = nil
                } else {
                    gone[kind]?[verse] = nil
                }
            }
            return best.values.sorted { ref($0) < ref($1) }
        }
        bookmarks = fold(bookmarks, other.bookmarks, kind: .bookmark, ref: \.ref, date: \.date, tie: { _ in "" })
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.ref < $1.ref }
        highlights = fold(highlights, other.highlights, kind: .highlight, ref: \.ref, date: \.date, tie: \.color.rawValue)
        notes = fold(notes, other.notes, kind: .note, ref: \.ref, date: \.modified, tie: \.text)
        removals = gone.flatMap { kind, verses in verses.map { Removal(kind: kind, ref: $0.key, date: $0.value) } }
        orderRemovals()
        return synced != before
    }

    // MARK: Files

    /// Reads `library.json` from a directory. A missing file gives an empty library. A corrupt or
    /// newer-schema file is first moved aside (`library.unreadable-<date>.json`) so the next save
    /// cannot overwrite the user's bookmarks and highlights. A file that is there but could not be
    /// read this time (locked before the first unlock, an I/O error) is left where it is and
    /// `save(to:)` throws for the rest of the session, for the same reason. It never throws.
    public static func load(from directory: URL) -> SavedLibrary {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { $0.schemaVersion <= currentSchemaVersion })
            ?? SavedLibrary()
    }

    public func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        highlights = (try c.decodeIfPresent([Highlight].self, forKey: .highlights) ?? []).sorted { $0.ref < $1.ref }
        history = try c.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? []
        // Schema 1 had no notes. Keep one note per verse, canonical order.
        var seen = Set<VerseRef>()
        notes = (try c.decodeIfPresent([PersonalNote].self, forKey: .notes) ?? [])
            .sorted { $0.ref < $1.ref }
            .filter { seen.insert($0.ref).inserted }
        // Schema 2 and older had no removals.
        removals = try c.decodeIfPresent([Removal].self, forKey: .removals) ?? []
        orderRemovals()
        // Older files are migrated in memory; a newer one is refused by `load` before use.
        schemaVersion = max(version, Self.currentSchemaVersion)
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, bookmarks, highlights, history, notes, removals
    }
}

/// What is kept in the reader's own iCloud so a new or second device gets it back: bookmarks,
/// highlights, personal notes and removals. Never the history, the reading place or settings.
public struct SyncedLibrary: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public var schemaVersion = SyncedLibrary.currentSchemaVersion
    public var bookmarks: [Bookmark]
    public var highlights: [Highlight]
    public var notes: [PersonalNote]
    public var removals: [Removal]

    public init(bookmarks: [Bookmark] = [], highlights: [Highlight] = [], notes: [PersonalNote] = [],
                removals: [Removal] = []) {
        self.bookmarks = bookmarks
        self.highlights = highlights
        self.notes = notes
        self.removals = removals
    }

    public var isEmpty: Bool { bookmarks.isEmpty && highlights.isEmpty && notes.isEmpty && removals.isEmpty }
}

/// Where the reader was: saved often, so it lives in its own small file.
public struct ReadingState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let fileName = "reading-state.json"

    public var schemaVersion = ReadingState.currentSchemaVersion
    public var position: VerseRef?
    /// How far into `position` the page began (0...1), so a page that starts mid-verse reopens
    /// on itself and not on the page where the verse starts. Absent in older files.
    public var positionFraction: Double?
    public var backStack: [VerseRef] = []
    /// Where listening last was. Absent in older files and before any listening.
    public var listening: ListeningPosition?
    /// What the rating prompt remembers (`RatingGate`). Absent in older files and until the app
    /// is first brought to the front. It stays in this file, on this device.
    public var rating: RatingRecord?

    public init(position: VerseRef? = nil, positionFraction: Double? = nil, backStack: [VerseRef] = [],
                listening: ListeningPosition? = nil, rating: RatingRecord? = nil) {
        self.position = position
        self.positionFraction = positionFraction
        self.backStack = backStack
        self.listening = listening
        self.rating = rating
    }

    public static func load(from directory: URL) -> ReadingState {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { $0.schemaVersion <= currentSchemaVersion })
            ?? ReadingState()
    }

    public func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }
}

extension ReaderSettings {
    public static let fileName = "settings.json"

    /// Missing or corrupt file: defaults (a corrupt file is moved aside first).
    public static func load(from directory: URL) -> ReaderSettings {
        JSONFile.load(directory.appendingPathComponent(fileName), accept: { _ in true }) ?? ReaderSettings()
    }

    public func save(to directory: URL) throws {
        try JSONFile.write(self, to: directory.appendingPathComponent(Self.fileName))
    }
}

/// Thrown by a save when the file on disk could not be read earlier in this session, so writing
/// would replace saved data the app never saw.
enum SavedFileError: Error, CustomStringConvertible, Equatable {
    case saveBlocked(file: String)

    var description: String {
        switch self {
        case .saveBlocked(let file): "\(file) could not be read earlier, so it is not being overwritten"
        }
    }
}

enum JSONFile {
    /// Paths that exist but could not be read (or could not be moved aside) this session.
    /// `write` refuses them so a good file is never replaced by an empty one.
    private static let blocked = Locked<Set<String>>([])

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    static func isBlocked(_ url: URL) -> Bool { blocked.withLock { $0.contains(key(url)) } }

    private static func setBlocked(_ isBlocked: Bool, _ url: URL) {
        blocked.withLock { set in
            if isBlocked { set.insert(key(url)) } else { set.remove(key(url)) }
        }
    }

    /// True when the error says the file (or its directory) is not there: the normal first run.
    private static func isMissingFile(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSCocoaErrorDomain {
            return e.code == CocoaError.Code.fileReadNoSuchFile.rawValue || e.code == CocoaError.Code.fileNoSuchFile.rawValue
        }
        return e.domain == NSPOSIXErrorDomain && e.code == Int(ENOENT)
    }

    /// Reads a saved file. Three cases give nil:
    /// - No file: the first run. Saving works as usual.
    /// - The file is there but reading it failed (file protection before the first unlock, an I/O
    ///   error). It is left alone and `write` to it throws until a later `load` reads it, because
    ///   the failure may pass and the file may be good.
    /// - The bytes were read but cannot be used (not this type, or `accept` refuses it). It is
    ///   renamed to `<name>.unreadable-<timestamp>.json`, so it is never overwritten.
    static func load<T: Decodable>(_ url: URL, accept: (T) -> Bool) -> T? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            setBlocked(!isMissingFile(error), url)
            return nil
        }
        setBlocked(false, url)
        if let value = try? JSONDecoder().decode(T.self, from: data), accept(value) { return value }
        let stamp = ISO8601DateFormatter.string(from: .now, timeZone: .gmt,
                                                formatOptions: [.withFullDate, .withTime])
        let name = url.deletingPathExtension().lastPathComponent + ".unreadable-\(stamp).json"
        do {
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
        } catch {
            // Still in place, so keep the next save off it.
            setBlocked(true, url)
        }
        return nil
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        guard !isBlocked(url) else { throw SavedFileError.saveBlocked(file: url.lastPathComponent) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
