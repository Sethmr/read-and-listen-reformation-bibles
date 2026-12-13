import Foundation

// What the large-screen read-along (Apple TV, Apple Vision Pro, the watch) draws: a chapter as
// verses of separate words, so the word being spoken can be marked and kept on screen. The words
// are the ones the timing files count (docs/DATA_FORMAT.md, "Voice pack"): the verse text split
// on single spaces, in either spelling, so `ListeningModel.currentWord` indexes them directly.

/// One verse of a chapter, ready for read-along.
public struct ReadAlongVerse: Identifiable, Equatable, Sendable {
    public let ref: VerseRef
    public let words: [String]
    public var id: VerseRef { ref }

    public init(ref: VerseRef, words: [String]) {
        self.ref = ref
        self.words = words
    }

    /// The words as the voice counts them: split on single spaces, empty pieces kept, so an index
    /// into this array is the index the timing file and `ListeningModel.currentWord` use.
    public static func words(of text: String) -> [String] {
        text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    }
}

/// A word on screen: the verse and the word's index in it, used as the identity to scroll to.
public struct ReadAlongWordID: Hashable, Sendable {
    public let verse: VerseRef
    public let word: Int

    public init(verse: VerseRef, word: Int) {
        self.verse = verse
        self.word = word
    }
}

/// The text sizes a large screen offers, named for the reader rather than in points.
public enum ReadAlongTextSize: String, CaseIterable, Codable, Sendable, Identifiable {
    case medium, large, larger, largest

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .medium: phrase("Medium")
        case .large: phrase("Large")
        case .larger: phrase("Larger")
        case .largest: phrase("Largest")
        }
    }

    /// Points on an Apple TV (1920 × 1080 points), read from a sofa about three metres away.
    /// The smallest is still larger than the system's body text there (29 pt).
    public var televisionPoints: Double {
        switch self {
        case .medium: 48
        case .large: 60
        case .larger: 76
        case .largest: 96
        }
    }

    /// Points in a visionOS window, read at about arm's length.
    public var visionPoints: Double {
        switch self {
        case .medium: 30
        case .large: 36
        case .larger: 44
        case .largest: 54
        }
    }

    public func larger() -> ReadAlongTextSize {
        let all = Self.allCases
        let at = all.firstIndex(of: self)!
        return all[min(at + 1, all.count - 1)]
    }

    public func smaller() -> ReadAlongTextSize {
        let all = Self.allCases
        let at = all.firstIndex(of: self)!
        return all[max(at - 1, 0)]
    }
}

/// The paces the large-screen read-along offers. A child learning to read follows best a little
/// slower; the voice keeps its pitch at every pace (`AudioPlaying.setRate`). Each is one of
/// `ListeningModel.rates`.
public enum ReadAlongPace: Double, CaseIterable, Codable, Sendable, Identifiable {
    case slower = 0.75
    case normal = 1
    case faster = 1.25

    public var id: Double { rawValue }

    public var displayName: String {
        switch self {
        case .slower: phrase("Slower")
        case .normal: phrase("Normal")
        case .faster: phrase("Faster")
        }
    }

    /// The pace nearest a listening rate (the saved rate may be one the iPhone offers, such as 2×).
    public init(rate: Double) {
        self = Self.allCases.min { abs($0.rawValue - rate) < abs($1.rawValue - rate) } ?? .normal
    }
}

extension AppModel {
    /// A chapter as verses of words, in the reader's spelling. Empty when the chapter is not in
    /// the data.
    public func readAlongVerses(_ chapter: ChapterRef) -> [ReadAlongVerse] {
        guard let content = store.chapter(chapter) else { return [] }
        return content.verses.map { verse in
            ReadAlongVerse(ref: VerseRef(book: chapter.book, chapter: chapter.chapter, verse: verse.n),
                           words: ReadAlongVerse.words(of: text(for: verse)))
        }
    }
}
