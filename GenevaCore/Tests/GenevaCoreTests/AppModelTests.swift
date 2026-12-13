import Foundation
import Testing
@testable import GenevaCore

@MainActor @Suite struct AppModelTests {
    func makeModel(_ dir: URL) throws -> AppModel {
        try AppModel(dataDirectory: Fixture.directory, saveDirectory: dir)
    }

    @Test func startsAtGenesisAndReopensWhereItWas() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        #expect(model.position == ref("GEN", 1, 1))
        model.chromeVisible = true
        model.readerDidShow(ref("GEN", 1, 4))
        #expect(model.position == ref("GEN", 1, 4))
        #expect(!model.chromeVisible)
        #expect(model.jumpToken == 0)
        model.saveNow()
        let reopened = try makeModel(dir)
        #expect(reopened.position == ref("GEN", 1, 4))
    }

    @Test func controlsStartHiddenAndToggle() throws {
        let model = try makeModel(Fixture.tempDirectory())
        #expect(!model.chromeVisible)
        #expect(!model.keepsChromeVisible)
        model.chromeVisible.toggle()
        #expect(model.chromeVisible)
        model.chromeVisible.toggle()
        #expect(!model.chromeVisible)
    }

    /// With VoiceOver or Switch Control the app sets `keepsChromeVisible`; nothing may then hide
    /// the controls, because there would be no way to bring them back.
    @Test func controlsCannotBeHiddenWhileTheyMustStayVisible() throws {
        let model = try makeModel(Fixture.tempDirectory())
        model.keepsChromeVisible = true
        #expect(model.chromeVisible)

        model.chromeVisible = false
        #expect(model.chromeVisible)
        // A tap on the middle of the page toggles.
        model.chromeVisible.toggle()
        #expect(model.chromeVisible)
        // A page turn by hand hides the controls, and still records the place.
        model.readerDidShow(ref("GEN", 1, 4))
        #expect(model.chromeVisible)
        #expect(model.position == ref("GEN", 1, 4))
        model.go(to: ref("JHN", 3, 16))
        #expect(model.chromeVisible)

        // Turning the assistive mode off leaves the controls up until they are next hidden.
        model.keepsChromeVisible = false
        #expect(model.chromeVisible)
        model.readerDidShow(ref("JHN", 3, 17))
        #expect(!model.chromeVisible)

        // Turning it on again brings them back.
        model.keepsChromeVisible = true
        #expect(model.chromeVisible)
    }

    @Test func fractionIntoTheTopVerseSurvivesARelaunch() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        model.readerDidShow(ref("GEN", 1, 4), fraction: 0.4)
        #expect(model.positionFraction == 0.4)
        model.saveNow()
        let reopened = try makeModel(dir)
        #expect(reopened.position == ref("GEN", 1, 4))
        #expect(reopened.positionFraction == 0.4)
        reopened.go(to: ref("JHN", 3, 16))
        #expect(reopened.positionFraction == 0)
    }

    @Test func aCorruptLibraryIsMovedAsideNotOverwritten() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        try Data("{\"schemaVersion\":1,\"bookm".utf8).write(to: url)
        let model = try makeModel(dir)
        #expect(model.library == SavedLibrary())
        model.readerDidShow(ref("GEN", 1, 4))
        model.saveNow()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let kept = try #require(names.first { $0.hasPrefix("library.unreadable-") })
        #expect(try String(contentsOf: dir.appendingPathComponent(kept), encoding: .utf8) == "{\"schemaVersion\":1,\"bookm")
    }

    @Test func aPositionSaveDoesNotRewriteAnUnchangedLibrary() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        model.saveNow()
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(SavedLibrary.fileName).path))
        model.addBookmark(ref("PSA", 23, 1))
        #expect(SavedLibrary.load(from: dir).isBookmarked(ref("PSA", 23, 1)))
    }

    /// The debounce is a gate the test opens, not a sleep, so a busy machine cannot make it late:
    /// nothing is written while the gate is shut, and the place is written once it opens.
    @Test func pageTurnIsSavedAfterADebounce() async throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        let gate = Gate()
        model.positionSaveDelay = { await gate.wait() }
        model.readerDidShow(ref("JHN", 3, 17))
        #expect(model.library.history.first?.ref == ref("JHN", 3, 17))
        let pending = try #require(model.positionSaveTask)
        for _ in 0..<20 { await Task.yield() }
        #expect(ReadingState.load(from: dir).position != ref("JHN", 3, 17), "saved before the debounce ended")
        await gate.open()
        await pending.value
        #expect(ReadingState.load(from: dir).position == ref("JHN", 3, 17))
    }

    /// A gate a task waits at until the test opens it.
    actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    @Test func jumpsAndBack() throws {
        let model = try makeModel(Fixture.tempDirectory())
        model.readerDidShow(ref("GEN", 1, 3))
        model.go(to: ref("JHN", 3, 16))
        #expect(model.position == ref("JHN", 3, 16))
        #expect(model.jumpToken == 1)
        #expect(model.canGoBack)
        model.go(to: ch("PSA", 23))
        #expect(model.position == ref("PSA", 23, 1))
        #expect(model.backStack == [ref("GEN", 1, 3), ref("JHN", 3, 16)])
        model.goBack()
        #expect(model.position == ref("JHN", 3, 16))
        #expect(model.jumpToken == 3)
        model.goBack()
        #expect(model.position == ref("GEN", 1, 3))
        #expect(!model.canGoBack)
        model.goBack()
        #expect(model.jumpToken == 4)
    }

    @Test func jumpToAMissingVerseLandsOnARealOne() throws {
        let model = try makeModel(Fixture.tempDirectory())
        model.go(to: ref("GEN", 2, 3))
        #expect(model.position == ref("GEN", 2, 4))
    }

    @Test func highlightsBumpTheRevisionAndPersist() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        model.highlight(ref("GEN", 1, 1), color: .yellow)
        model.highlight(ref("GEN", 1, 1), color: .yellow)
        model.highlight(ref("GEN", 1, 3), color: .blue)
        #expect(model.contentRevision == 2)
        #expect(model.highlights(in: ch("GEN", 1)) == [1: .yellow, 3: .blue])
        model.removeHighlight(ref("GEN", 1, 3))
        #expect(model.contentRevision == 3)
        model.toggleBookmark(ref("PSA", 23, 1))
        #expect(model.isBookmarked(ref("PSA", 23, 1)))
        #expect(model.contentRevision == 3)

        let reopened = try makeModel(dir)
        #expect(reopened.highlights(in: ch("GEN", 1)) == [1: .yellow])
        #expect(reopened.isBookmarked(ref("PSA", 23, 1)))
    }

    @Test func settingsPersistAndDriveText() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        let verse = try #require(model.chapter(ch("GEN", 1))?.verse(1))
        #expect(model.text(for: verse).contains("heaven"))
        model.settings.modernLetters = false
        #expect(model.text(for: verse).contains("heauen"))
        model.settings.theme = .black
        let reopened = try makeModel(dir)
        #expect(reopened.settings.modernLetters == false)
        #expect(reopened.settings.theme == .black)
    }

    @Test func citationAndNotes() throws {
        let model = try makeModel(Fixture.tempDirectory())
        #expect(model.citation(for: ref("GEN", 1, 3))
                == "\u{201C}Then God said, Let there be light: And there was light.\u{201D}\nGenesis 1:3 (Geneva Bible, 1599)")
        #expect(model.notes(for: ref("JHN", 3, 16)).first?.key == "m")
        #expect(model.parseReference("jn 3:16")?.target == ref("JHN", 3, 16))
    }

    @Test func corruptSaveFilesNeverCrash() throws {
        let dir = Fixture.tempDirectory()
        for name in [SavedLibrary.fileName, ReaderSettings.fileName, ReadingState.fileName] {
            try Data("\u{0}garbage".utf8).write(to: dir.appendingPathComponent(name))
        }
        let model = try makeModel(dir)
        #expect(model.position == ref("GEN", 1, 1))
        #expect(model.settings == ReaderSettings())
        #expect(model.library == SavedLibrary())
    }

    @Test func savedPositionInAnUnknownBookFallsBack() throws {
        let dir = Fixture.tempDirectory()
        try ReadingState(position: ref("TOB", 1, 1)).save(to: dir)
        #expect(try makeModel(dir).position == ref("GEN", 1, 1))
    }

    @Test func previewWorksWithoutData() {
        let model = AppModel.preview()
        #expect(model.saveDirectory == nil)
        #expect(model.chapter(model.position.chapterRef) != nil)
        model.go(to: ref("JHN", 3, 16))
        #expect(model.position == ref("JHN", 3, 16))
    }
}

@Suite struct RealDataTests {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Geneva/Resources")
    static let present = FileManager.default.fileExists(
        atPath: directory.appendingPathComponent("bible-index.json").path)

    @Test(.enabled(if: present, "Geneva/Resources/bible-index.json not built yet"))
    func fullBibleLoads() async throws {
        let store = try BibleStore(directory: Self.directory)
        #expect(store.books.count == 66)
        #expect(store.books.reduce(0) { $0 + $1.chapterCount } == 1189)
        #expect(store.books.reduce(0) { $0 + $1.verseCounts.reduce(0, +) } == 31090)
        let texts = try store.loadAllTexts()
        #expect(texts.reduce(0) { $0 + $1.chapters.count } == 1189)
        #expect(texts.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } } == 31090)
        #expect(store.nextChapter(after: ChapterRef(book: "GEN", chapter: 50)) == ChapterRef(book: "EXO", chapter: 1))
        let search = BibleSearch(store: store)
        let clock = ContinuousClock()
        let start = clock.now
        let love = try await search.search("love")
        print("First full search: \(clock.now - start), \(love.totalCount) verses")
        #expect(love.totalCount > 100)
        #expect(try await search.search("loue", modernLetters: false).totalCount == love.totalCount)
        for hit in love.hits { #expect(hit.text[hit.range].lowercased() == "love") }

        let parser = ReferenceParser(store: store)
        #expect(parser.parse("Psalm 119:105")?.target == VerseRef(book: "PSA", chapter: 119, verse: 105))
        for input in ["John 3:16", "jn 3:16", "1 cor 13", "ps 23", "song 2", "rev 22 21", "1jn 4.8", "gen"] {
            #expect(parser.parse(input) != nil, "\(input)")
        }

        // Every note's word index falls inside its verse in both spellings.
        var badWordIndexes = 0
        for book in store.books {
            for (chapterNumber, byVerse) in try store.notes(of: book.id).chapters {
                for (verseNumber, notes) in byVerse {
                    let r = VerseRef(book: book.id, chapter: Int(chapterNumber)!, verse: Int(verseNumber)!)
                    guard let verse = store.verse(r) else { badWordIndexes += 1; continue }
                    let words = verse.original.split(separator: " ", omittingEmptySubsequences: false).count
                    badWordIndexes += notes.filter { ($0.wordIndex ?? 0) >= words }.count
                }
            }
        }
        #expect(badWordIndexes == 0)
    }
}
