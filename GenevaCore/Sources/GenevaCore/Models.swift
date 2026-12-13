import Foundation

public enum Testament: String, Codable, Sendable, Hashable {
    case old = "OT"
    case new = "NT"
}

/// One book as listed in `bible-index.json`.
public struct BookInfo: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let ordinal: Int
    public let name: String
    public let longName: String
    public let abbrev: String
    public let testament: Testament
    public let verseCounts: [Int]
    /// What a reader may type for this book in a reference search, when the edition gives its
    /// own list (a sibling edition does; the English index gives none and the parser's built-in
    /// English list is used). Lower case, no accents.
    public let aliases: [String]?
    /// The word for one chapter of this book where it is not the book's name: "Salmo" for the
    /// Psalms of a Spanish edition. The English index gives none and "Psalm" is built in.
    public let chapterName: String?

    public init(id: String, ordinal: Int, name: String, longName: String, abbrev: String,
                testament: Testament, verseCounts: [Int], aliases: [String]? = nil, chapterName: String? = nil) {
        self.id = id
        self.ordinal = ordinal
        self.name = name
        self.longName = longName
        self.abbrev = abbrev
        self.testament = testament
        self.verseCounts = verseCounts
        self.aliases = aliases
        self.chapterName = chapterName
    }

    public var chapterCount: Int { verseCounts.count }

    /// "Psalm" for the Psalms (one psalm is a chapter), else the book name.
    public var chapterTitleName: String { chapterName ?? (id == "PSA" ? "Psalm" : name) }

    /// True when a chapter of this book is headed by its own word and number ("Psalm 23"),
    /// not by "Chapter 23".
    public var hasChapterName: Bool { chapterName != nil || id == "PSA" }
}

/// The 66 USFM codes in canonical order. Ordering a `VerseRef` uses this, so it works
/// without a store.
public enum Canon {
    public static let bookIDs: [String] = [
        "GEN", "EXO", "LEV", "NUM", "DEU", "JOS", "JDG", "RUT", "1SA", "2SA", "1KI", "2KI",
        "1CH", "2CH", "EZR", "NEH", "EST", "JOB", "PSA", "PRO", "ECC", "SNG", "ISA", "JER",
        "LAM", "EZK", "DAN", "HOS", "JOL", "AMO", "OBA", "JON", "MIC", "NAM", "HAB", "ZEP",
        "HAG", "ZEC", "MAL", "MAT", "MRK", "LUK", "JHN", "ACT", "ROM", "1CO", "2CO", "GAL",
        "EPH", "PHP", "COL", "1TH", "2TH", "1TI", "2TI", "TIT", "PHM", "HEB", "JAS", "1PE",
        "2PE", "1JN", "2JN", "3JN", "JUD", "REV",
    ]
    static let ordinals: [String: Int] = Dictionary(
        uniqueKeysWithValues: bookIDs.enumerated().map { ($0.element, $0.offset + 1) })

    /// 1...66, or 1000 for an unknown id so unknown books sort last.
    public static func ordinal(of bookID: String) -> Int { ordinals[bookID] ?? 1000 }
}

/// A chapter address: book id and chapter number.
public struct ChapterRef: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let book: String
    public let chapter: Int

    public init(book: String, chapter: Int) {
        self.book = book
        self.chapter = chapter
    }

    public static func < (a: ChapterRef, b: ChapterRef) -> Bool {
        let oa = Canon.ordinal(of: a.book), ob = Canon.ordinal(of: b.book)
        return oa != ob ? oa < ob : a.chapter < b.chapter
    }

    public var description: String { "\(book) \(chapter)" }
}

/// A verse address. Ordered canonically (book order, then chapter, then verse).
public struct VerseRef: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let book: String
    public let chapter: Int
    public let verse: Int

    public init(book: String, chapter: Int, verse: Int) {
        self.book = book
        self.chapter = chapter
        self.verse = verse
    }

    public var chapterRef: ChapterRef { ChapterRef(book: book, chapter: chapter) }

    public static func < (a: VerseRef, b: VerseRef) -> Bool {
        if a.chapterRef != b.chapterRef { return a.chapterRef < b.chapterRef }
        return a.verse < b.verse
    }

    public var description: String { "\(book) \(chapter):\(verse)" }
}

/// One verse. `modern` is nil when the modern-letters text equals the original.
public struct Verse: Codable, Sendable, Hashable, Identifiable {
    public let n: Int
    public let original: String
    public let modern: String?

    public init(n: Int, original: String, modern: String? = nil) {
        self.n = n
        self.original = original
        self.modern = modern
    }

    public var id: Int { n }

    /// The text to show: modern letters when asked and present, else the 1599 original.
    public func text(modernLetters: Bool) -> String {
        modernLetters ? (modern ?? original) : original
    }

    enum CodingKeys: String, CodingKey {
        case n
        case original = "o"
        case modern = "m"
    }
}

public struct Chapter: Codable, Sendable, Hashable {
    public let n: Int
    public let verses: [Verse]
    /// A title the text itself gives the chapter and prints above verse 1 (a psalm's
    /// superscription, "Salmo de David."). nil where the edition's data gives none.
    public let title: String?

    public init(n: Int, verses: [Verse], title: String? = nil) {
        self.n = n
        self.verses = verses
        self.title = title
    }

    enum CodingKeys: String, CodingKey {
        case n
        case verses
        case title = "t"
    }

    public func verse(_ number: Int) -> Verse? { verses.first { $0.n == number } }
}

/// The text of one book (`bible-<ID>.json`).
public struct BookText: Codable, Sendable {
    public let id: String
    public let chapters: [Chapter]

    public init(id: String, chapters: [Chapter]) {
        self.id = id
        self.chapters = chapters
    }

    public func chapter(_ n: Int) -> Chapter? {
        if n >= 1, n <= chapters.count, chapters[n - 1].n == n { return chapters[n - 1] }
        return chapters.first { $0.n == n }
    }
}

/// One Geneva marginal note on a verse.
public struct Note: Codable, Sendable, Hashable {
    /// The printed key ("a", "b", "1").
    public let key: String
    /// The word or phrase the note hangs on, if the notes give one.
    public let anchor: String?
    /// 0-based index of the word (verse text split on single spaces) the marker sits before.
    /// nil: put the marker at the end of the verse.
    public let wordIndex: Int?
    public let text: String

    public init(key: String, anchor: String? = nil, wordIndex: Int? = nil, text: String) {
        self.key = key
        self.anchor = anchor
        self.wordIndex = wordIndex
        self.text = text
    }

    enum CodingKeys: String, CodingKey {
        case key = "k"
        case anchor
        case wordIndex = "w"
        case text
    }
}

/// The notes of one book (`notes-<ID>.json`).
public struct BookNotes: Codable, Sendable {
    public let id: String
    public let argument: String?
    /// chapter number -> verse number -> notes, as in the file.
    public let chapters: [String: [String: [Note]]]

    public init(id: String, argument: String? = nil, chapters: [String: [String: [Note]]] = [:]) {
        self.id = id
        self.argument = argument
        self.chapters = chapters
    }

    /// Notes of a chapter keyed by verse number.
    public func notes(chapter: Int) -> [Int: [Note]] {
        guard let byVerse = chapters[String(chapter)] else { return [:] }
        var result: [Int: [Note]] = [:]
        for (verse, notes) in byVerse {
            if let v = Int(verse) { result[v] = notes }
        }
        return result
    }
}

/// `bible-index.json`.
public struct BibleIndex: Codable, Sendable {
    public let edition: String
    public let source: String
    public let books: [BookInfo]
    /// The text's language ("es"). Absent in the English index.
    public let language: String?
    /// How search folds letters: "accents" (á finds a). Absent: the 1599 u/v and i/j folding.
    public let searchFold: String?
    /// false when the edition has no "Modern letters" spelling to switch to. Absent: it has.
    public let modernLetters: Bool?
    /// Words typed before a numbered book ("primera": "1"). Absent: the English ones.
    public let ordinals: [String: String]?
    /// Chapters whose text is another translation's ("JOB": "Ostervald", "EXO 10": "Ostervald"), keyed
    /// by book or by "BOOK chapter". Absent: every chapter is the edition's own.
    public let chapterEditions: [String: String]?

    public init(edition: String, source: String, books: [BookInfo], language: String? = nil,
                searchFold: String? = nil, modernLetters: Bool? = nil, ordinals: [String: String]? = nil,
                chapterEditions: [String: String]? = nil) {
        self.edition = edition
        self.source = source
        self.books = books
        self.language = language
        self.searchFold = searchFold
        self.modernLetters = modernLetters
        self.ordinals = ordinals
        self.chapterEditions = chapterEditions
    }
}

/// How search compares letters (see `BibleSearch`).
public enum SearchFold: Sendable, Equatable {
    /// The 1599 letters: v with u, j with i. The English app.
    case oldLetters
    /// Accents and other marks are ignored: "jehova" finds "Jehová".
    case accents
}

/// A phrase of the interface in the app's language. The English phrase is its own key: a
/// sibling app carries a string table that gives it in its language, and the English app has no
/// table, so it reads back unchanged (as it does in this package's tests).
public func phrase(_ english: String) -> String {
    Bundle.main.localizedString(forKey: english, value: english, table: nil)
}

// MARK: - Reference formatting

public enum ReferenceStyle: Sendable {
    /// "Genesis 1:3", "Psalm 23:1"
    case full
    /// "Gen 1:3", "Psa 23:1"
    case short
}

extension BookInfo {
    /// "Genesis 1:3" / "Gen 1:3". Psalms read "Psalm 23:1".
    public func format(_ ref: VerseRef, style: ReferenceStyle = .full) -> String {
        "\(style == .full ? chapterTitleName : abbrev) \(ref.chapter):\(ref.verse)"
    }

    /// "Genesis 1" / "Psalm 23" / "Gen 1".
    public func format(chapter: Int, style: ReferenceStyle = .full) -> String {
        "\(style == .full ? chapterTitleName : abbrev) \(chapter)"
    }
}
