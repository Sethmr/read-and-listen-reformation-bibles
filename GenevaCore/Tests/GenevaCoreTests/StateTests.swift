import Foundation
import Testing
@testable import GenevaCore

@Suite struct SettingsTests {
    @Test func defaults() {
        let s = ReaderSettings()
        #expect(s.theme == .night)
        #expect(s.font == .newYork)
        #expect(s.fontSize == 19)
        #expect(s.leading == .normal && s.leading.multiple == 1.45)
        #expect(s.verseLayout == .versePerLine)
        #expect(s.showVerseNumbers && !s.justified && s.modernLetters && s.showNoteMarkers)
        #expect(s.openLayout == .twoPages)
        #expect(!s.keepScreenOn)
    }

    /// The two-page setting is named for what the right-hand page shows. The saved values (also
    /// the `-genevaOpenLayout` launch argument) must not move with the wording.
    @Test func openLayoutNamesAndSavedValues() {
        #expect(OpenLayout.twoPages.displayName == "Next page")
        #expect(OpenLayout.textAndNotes.displayName == "Geneva notes")
        #expect(OpenLayout.twoPages.rawValue == "twoPages")
        #expect(OpenLayout.textAndNotes.rawValue == "textAndNotes")
    }

    @Test func fontSizeClamps() {
        var s = ReaderSettings()
        s.fontSize = 50
        #expect(s.fontSize == 34)
        s.fontSize = 2
        #expect(s.fontSize == 14)
    }

    @Test func layoutKeyChangesOnlyForTypesetting() {
        let base = ReaderSettings()
        var s = base
        s.theme = .paper
        s.openLayout = .textAndNotes
        s.keepScreenOn = true
        #expect(s.layoutKey == base.layoutKey)

        let changes: [(inout ReaderSettings) -> Void] = [
            { $0.font = .charter }, { $0.fontSize = 20 }, { $0.leading = .relaxed },
            { $0.verseLayout = .flowing }, { $0.showVerseNumbers = false }, { $0.justified = true },
            { $0.modernLetters = false }, { $0.showNoteMarkers = false },
        ]
        for change in changes {
            var t = base
            change(&t)
            #expect(t.layoutKey != base.layoutKey)
        }
    }

    @Test func roundTripAndCorruptFile() throws {
        let dir = Fixture.tempDirectory()
        #expect(ReaderSettings.load(from: dir) == ReaderSettings())
        var s = ReaderSettings()
        s.theme = .black
        s.font = .palatino
        s.fontSize = 24
        s.justified = true
        try s.save(to: dir)
        #expect(ReaderSettings.load(from: dir) == s)

        try Data("{not json".utf8).write(to: dir.appendingPathComponent(ReaderSettings.fileName))
        #expect(ReaderSettings.load(from: dir) == ReaderSettings())
    }

    @Test func partialFileKeepsDefaults() throws {
        let json = #"{"theme":"paper","fontSize":99,"font":"comicSans"}"#
        let s = try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        #expect(s.theme == .paper)
        #expect(s.fontSize == 34)
        #expect(s.font == .newYork)
        #expect(s.showVerseNumbers)
    }
}

@Suite struct LibraryTests {
    @Test func bookmarksHighlightsHistory() {
        var lib = SavedLibrary()
        lib.addBookmark(ref("JHN", 3, 16))
        lib.addBookmark(ref("JHN", 3, 16))
        lib.addBookmark(ref("GEN", 1, 1))
        #expect(lib.bookmarks.map(\.ref) == [ref("GEN", 1, 1), ref("JHN", 3, 16)])
        lib.removeBookmark(ref("GEN", 1, 1))
        #expect(!lib.isBookmarked(ref("GEN", 1, 1)))

        lib.setHighlight(.blue, for: ref("GEN", 1, 3))
        lib.setHighlight(.yellow, for: ref("GEN", 1, 1))
        lib.setHighlight(.rose, for: ref("GEN", 1, 3))
        lib.setHighlight(.green, for: ref("GEN", 2, 1))
        #expect(lib.highlights.map(\.ref) == [ref("GEN", 1, 1), ref("GEN", 1, 3), ref("GEN", 2, 1)])
        #expect(lib.highlights(in: ch("GEN", 1)) == [1: .yellow, 3: .rose])
        lib.removeHighlight(ref("GEN", 1, 1))
        #expect(lib.highlightColor(for: ref("GEN", 1, 1)) == nil)

        lib.recordVisit(ref("GEN", 1, 1))
        lib.recordVisit(ref("JHN", 3, 16))
        lib.recordVisit(ref("GEN", 1, 4))
        #expect(lib.history.map(\.ref) == [ref("GEN", 1, 4), ref("JHN", 3, 16)])
        for c in 1...150 { lib.recordVisit(ref("PSA", c, 1)) }
        #expect(lib.history.count == SavedLibrary.historyLimit)
    }

    @Test func roundTrip() throws {
        let dir = Fixture.tempDirectory()
        var lib = SavedLibrary()
        lib.addBookmark(ref("PSA", 23, 1))
        lib.setHighlight(.green, for: ref("JHN", 3, 16))
        lib.recordVisit(ref("REV", 22, 20))
        try lib.save(to: dir)
        #expect(SavedLibrary.load(from: dir) == lib)
    }

    @Test func missingCorruptOrNewerFileStartsEmpty() throws {
        let dir = Fixture.tempDirectory()
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        try Data([0xFF, 0x00, 0x7B]).write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        try Data(#"{"schemaVersion":99,"bookmarks":[]}"#.utf8).write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        try Data(#"{"bookmarks":"nope"}"#.utf8).write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
    }

    @Test func readingStateRoundTrip() throws {
        let dir = Fixture.tempDirectory()
        #expect(ReadingState.load(from: dir) == ReadingState())
        let state = ReadingState(position: ref("PSA", 23, 2), backStack: [ref("GEN", 1, 1)])
        try state.save(to: dir)
        #expect(ReadingState.load(from: dir) == state)
        try Data("garbage".utf8).write(to: dir.appendingPathComponent(ReadingState.fileName))
        #expect(ReadingState.load(from: dir) == ReadingState())
    }
}

@Suite struct ContrastTests {
    @Test func contrastFunction() {
        let black = RGBColor(hex: 0x000000), white = RGBColor(hex: 0xFFFFFF)
        #expect(abs(RGBColor.contrast(black, white) - 21) < 0.001)
        #expect(abs(RGBColor.contrast(white, white) - 1) < 0.001)
        #expect(abs(RGBColor.contrast(RGBColor(hex: 0x777777), white) - 4.48) < 0.01)
    }

    @Test(arguments: Theme.allCases)
    func themeContrast(_ theme: Theme) {
        let p = theme.palette
        #expect(RGBColor.contrast(p.text, p.background) >= 7)
        #expect(RGBColor.contrast(p.secondary, p.background) >= 4.5)
        #expect(RGBColor.contrast(p.secondaryHighContrast, p.background) >= 7)
        #expect(RGBColor.contrast(p.accent, p.background) >= 4.5)
        // The rule is a quiet divider, not text.
        #expect(RGBColor.contrast(p.rule, p.background) < 1.6)
        for color in HighlightColor.allCases {
            let fill = p.highlight(color)
            #expect(RGBColor.contrast(p.text, fill) >= 7, "\(theme) \(color)")
            #expect(RGBColor.contrast(p.secondary, fill) >= 3, "\(theme) \(color)")
            // Note markers sit inside highlighted verses (verse numbers are kept out of the fill).
            #expect(RGBColor.contrast(p.accent, fill) >= 4.5, "\(theme) \(color)")
            // A highlight must be visible against the page.
            #expect(RGBColor.contrast(fill, p.background) >= 1.2, "\(theme) \(color)")
        }
    }

    @Test func specColours() {
        #expect(ThemePalette.night.background == RGBColor(hex: 0x101012))
        #expect(ThemePalette.night.text == RGBColor(hex: 0xDAD5CA))
        #expect(ThemePalette.black.text == RGBColor(hex: 0xC8C3B8))
        #expect(ThemePalette.paper.background == RGBColor(hex: 0xF4EFE4))
        #expect(ThemePalette.night.accent == RGBColor(hex: 0xC9A45C))
        #expect(!Theme.paper.isDark && Theme.night.isDark && Theme.black.isDark)
    }
}
