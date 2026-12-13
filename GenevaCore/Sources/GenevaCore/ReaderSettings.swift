import Foundation

public enum Theme: String, Codable, Sendable, CaseIterable, Identifiable {
    case night, black, paper
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .night: phrase("Night")
        case .black: phrase("Black")
        case .paper: phrase("Paper")
        }
    }
    /// True for the dark themes; the app sets its colour scheme from this.
    public var isDark: Bool { self != .paper }
    public var palette: ThemePalette { ThemePalette.palette(for: self) }
}

public enum FontChoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case newYork, iowan, charter, palatino, georgia, sanFrancisco
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .newYork: "New York"
        case .iowan: "Iowan Old Style"
        case .charter: "Charter"
        case .palatino: "Palatino"
        case .georgia: "Georgia"
        case .sanFrancisco: "San Francisco"
        }
    }
    /// The font family name for the faces loaded by name; nil for the two system designs.
    public var familyName: String? {
        switch self {
        case .newYork, .sanFrancisco: nil
        case .iowan: "Iowan Old Style"
        case .charter: "Charter"
        case .palatino: "Palatino"
        case .georgia: "Georgia"
        }
    }
}

public enum Leading: String, Codable, Sendable, CaseIterable, Identifiable {
    case compact, normal, relaxed
    public var id: String { rawValue }
    /// Line height as a multiple of the font size.
    public var multiple: Double {
        switch self {
        case .compact: 1.3
        case .normal: 1.45
        case .relaxed: 1.6
        }
    }
    public var displayName: String {
        switch self {
        case .compact: phrase("Compact")
        case .normal: phrase("Normal")
        case .relaxed: phrase("Relaxed")
        }
    }
}

public enum VerseLayout: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Each verse starts its own line (the Geneva way).
    case versePerLine
    /// Verses run together as prose.
    case flowing
    public var id: String { rawValue }
    public var displayName: String { self == .versePerLine ? phrase("Verse per line") : phrase("Flowing text") }
}

/// What the right-hand page holds when the window is wide enough for a spread (any wide
/// window, not only an open folding phone). On a narrow window the setting does nothing.
public enum OpenLayout: String, Codable, Sendable, CaseIterable, Identifiable {
    /// The next page of text.
    case twoPages
    /// The Geneva notes for the verses on the left page.
    case textAndNotes
    public var id: String { rawValue }
    /// Names what the right-hand page shows; the settings label them "Right-hand page".
    public var displayName: String { self == .twoPages ? phrase("Next page") : phrase("Geneva notes") }
}

public struct ReaderSettings: Codable, Equatable, Sendable {
    public static let fontSizeRange: ClosedRange<Double> = 14...34
    public static let defaultFontSize: Double = 19

    public var theme: Theme = .night
    public var font: FontChoice = .newYork
    /// Points before Dynamic Type scaling. Clamped to `fontSizeRange`.
    public var fontSize: Double = ReaderSettings.defaultFontSize {
        didSet { fontSize = min(max(fontSize, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound) }
    }
    public var leading: Leading = .normal
    public var verseLayout: VerseLayout = .versePerLine
    public var showVerseNumbers = true
    /// Justified text, with hyphenation on. Off: ragged right.
    public var justified = false
    public var modernLetters = true
    public var showNoteMarkers = true
    public var openLayout: OpenLayout = .twoPages
    public var keepScreenOn = false
    /// A fine dotted line under the old words the glossary explains; a tap on one shows its
    /// meaning. Only an edition with a glossary (the 1599 English) offers it.
    public var markOldWords = true
    /// The optional study reminder (docs/REMINDERS.md). Off by default. Not part of
    /// `layoutKey`: it changes nothing on the page.
    public var studyReminder = StudyReminder()
    /// Optional scripture notifications (docs/REMINDERS.md), with their place in the shuffle.
    /// Not part of `layoutKey`.
    public var scriptureNotice = ScriptureNotice()
    /// With VoiceOver on, say the chapter's name when the voice moves on into a new chapter
    /// (docs/ACCESSIBILITY.md). Nothing else is announced while it plays. Not in `layoutKey`.
    public var announceChapters = true

    public init() {}

    /// Changes exactly when the text must be typeset and paginated again. Theme, open layout
    /// and keep-screen-on are not in it: a theme change only recolours the page. Dynamic Type
    /// is not in it either; the reader adds the content size category itself.
    public var layoutKey: String {
        [font.rawValue, String(fontSize), leading.rawValue, verseLayout.rawValue,
         String(showVerseNumbers), String(justified), String(modernLetters), String(showNoteMarkers),
         String(markOldWords)]
            .joined(separator: "|")
    }

    // Missing keys take their defaults, so a file from an older build still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReaderSettings()
        theme = (try? c.decodeIfPresent(Theme.self, forKey: .theme)) ?? d.theme
        font = (try? c.decodeIfPresent(FontChoice.self, forKey: .font)) ?? d.font
        let size = (try? c.decodeIfPresent(Double.self, forKey: .fontSize)) ?? d.fontSize
        fontSize = min(max(size, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
        leading = (try? c.decodeIfPresent(Leading.self, forKey: .leading)) ?? d.leading
        verseLayout = (try? c.decodeIfPresent(VerseLayout.self, forKey: .verseLayout)) ?? d.verseLayout
        showVerseNumbers = (try? c.decodeIfPresent(Bool.self, forKey: .showVerseNumbers)) ?? d.showVerseNumbers
        justified = (try? c.decodeIfPresent(Bool.self, forKey: .justified)) ?? d.justified
        modernLetters = (try? c.decodeIfPresent(Bool.self, forKey: .modernLetters)) ?? d.modernLetters
        showNoteMarkers = (try? c.decodeIfPresent(Bool.self, forKey: .showNoteMarkers)) ?? d.showNoteMarkers
        openLayout = (try? c.decodeIfPresent(OpenLayout.self, forKey: .openLayout)) ?? d.openLayout
        keepScreenOn = (try? c.decodeIfPresent(Bool.self, forKey: .keepScreenOn)) ?? d.keepScreenOn
        markOldWords = (try? c.decodeIfPresent(Bool.self, forKey: .markOldWords)) ?? d.markOldWords
        studyReminder = (try? c.decodeIfPresent(StudyReminder.self, forKey: .studyReminder)) ?? d.studyReminder
        scriptureNotice = (try? c.decodeIfPresent(ScriptureNotice.self, forKey: .scriptureNotice)) ?? d.scriptureNotice
        announceChapters = (try? c.decodeIfPresent(Bool.self, forKey: .announceChapters)) ?? d.announceChapters
    }

    enum CodingKeys: String, CodingKey {
        case theme, font, fontSize, leading, verseLayout, showVerseNumbers, justified
        case modernLetters, showNoteMarkers, openLayout, keepScreenOn, markOldWords, studyReminder, scriptureNotice
        case announceChapters
    }
}
