import Foundation
import Testing
@testable import GenevaCore

enum Fixture {
    static let directory = Bundle.module.url(forResource: "Fixture", withExtension: nil)!
    static let store = try! BibleStore(directory: directory)

    static func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("GenevaCoreTests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

func ref(_ book: String, _ chapter: Int, _ verse: Int) -> VerseRef {
    VerseRef(book: book, chapter: chapter, verse: verse)
}

func ch(_ book: String, _ chapter: Int) -> ChapterRef { ChapterRef(book: book, chapter: chapter) }

@Suite struct DecodingTests {
    let store = Fixture.store

    @Test func indexLoads() {
        #expect(store.books.count == 66)
        #expect(store.books.first?.id == "GEN")
        #expect(store.books.last?.id == "REV")
        #expect(store.oldTestament.count == 39)
        #expect(store.newTestament.count == 27)
        #expect(store.book("PSA")?.chapterCount == 150)
        #expect(store.edition == "Geneva Bible, 1599")
    }

    @Test func missingIndexThrowsClearly() {
        let empty = Fixture.tempDirectory()
        #expect(throws: BibleStoreError.missingIndex(empty)) { try BibleStore(directory: empty) }
    }

    @Test func missingBookFileThrowsAtOpen() throws {
        let dir = Fixture.tempDirectory()
        try FileManager.default.copyItem(at: Fixture.directory.appendingPathComponent("bible-index.json"),
                                         to: dir.appendingPathComponent("bible-index.json"))
        #expect(throws: BibleStoreError.self) { try BibleStore(directory: dir) }
    }

    /// The App Store build leaves the notes files out. Such a copy opens, reports that it has
    /// no notes, and reads every verse as having none, so the app can hide its notes controls.
    @Test func aCopyWithoutNotesFilesOpensAndHasNoNotes() throws {
        #expect(store.hasNotes)
        #expect(!store.notes(for: ref("GEN", 1, 1)).isEmpty)

        let dir = Fixture.tempDirectory()
        for name in try FileManager.default.contentsOfDirectory(atPath: Fixture.directory.path)
        where !name.hasPrefix("notes-") {
            try FileManager.default.copyItem(at: Fixture.directory.appendingPathComponent(name),
                                             to: dir.appendingPathComponent(name))
        }
        let bare = try BibleStore(directory: dir)
        #expect(!bare.hasNotes)
        #expect(bare.notes(for: ref("GEN", 1, 1)).isEmpty)
        #expect(bare.notes(for: ch("JHN", 3)).isEmpty)
        #expect(bare.argument(of: "GEN") == nil)
        #expect(bare.chapter(book: "GEN", chapter: 1)?.verses.isEmpty == false)
        #expect(bare.attribution() != nil)
    }

    @Test func versesDecode() throws {
        let gen1 = try #require(store.chapter(book: "GEN", chapter: 1))
        #expect(gen1.verses.count == 5)
        let v1 = try #require(gen1.verse(1))
        #expect(v1.original.contains("heauen"))
        #expect(v1.modern?.contains("heaven") == true)
        #expect(v1.text(modernLetters: true).contains("heaven"))
        #expect(v1.text(modernLetters: false).contains("heauen"))
        // A verse with no "m" uses the original for both spellings.
        let v3 = try #require(gen1.verse(3))
        #expect(v3.modern == nil)
        #expect(v3.text(modernLetters: true) == v3.original)
    }

    @Test func skippedVerseNumbersKept() throws {
        let gen2 = try #require(store.chapter(book: "GEN", chapter: 2))
        #expect(gen2.verses.map(\.n) == [1, 2, 4])
        #expect(gen2.verse(3) == nil)
    }

    @Test func chaptersOutsideTheIndexAreNil() {
        #expect(store.chapter(book: "GEN", chapter: 51) == nil)
        #expect(store.chapter(book: "GEN", chapter: 0) == nil)
        #expect(store.chapter(book: "XYZ", chapter: 1) == nil)
        #expect(throws: BibleStoreError.unknownBook("XYZ")) { try store.text(of: "XYZ") }
    }

    @Test func notesDecode() throws {
        let notes = store.notes(for: ch("GEN", 1))
        let v1 = try #require(notes[1])
        #expect(v1.count == 2)
        #expect(v1[0] == Note(key: "a", anchor: "beginning", wordIndex: 2,
                              text: "First of all, and before any creature was, God made heaven and earth out of nothing."))
        #expect(v1[1].anchor == nil)
        #expect(v1[1].wordIndex == nil)
        #expect(store.notes(for: ref("GEN", 1, 2)).first?.wordIndex == 18)
        #expect(store.notes(for: ref("GEN", 1, 3)).isEmpty)
        #expect(store.argument(of: "GEN") == "Moses in effect declares three things.")
        #expect(store.argument(of: "JHN") == nil)
    }

    @Test func missingNotesFileMeansNoNotes() {
        #expect(store.notes(for: ch("REV", 22)).isEmpty)
    }

    @Test func noteWordIndexPointsInsideBothSpellings() throws {
        for (verseNumber, notes) in store.notes(for: ch("GEN", 1)) {
            let verse = try #require(store.verse(ref("GEN", 1, verseNumber)))
            for note in notes {
                guard let w = note.wordIndex else { continue }
                #expect(w < verse.original.split(separator: " ").count)
                #expect(w < verse.text(modernLetters: true).split(separator: " ").count)
            }
        }
    }

    @Test func attributionReads() {
        #expect(store.attribution()?.hasPrefix("Test fixture") == true)
    }

    @Test func textCacheKeepsOnlyTheMostRecentlyUsedBooks() throws {
        let fresh = try BibleStore(directory: Fixture.directory)
        let limit = BibleStore.textCacheLimit
        let ids = fresh.books.map(\.id)
        #expect(limit >= 2 && limit < ids.count)
        for id in ids { _ = try fresh.text(of: id) }
        #expect(fresh.cachedTextIDs == Array(ids.suffix(limit)))

        // Using a cached book keeps it; the least recently used one goes when another loads.
        let oldest = ids[ids.count - limit]
        _ = try fresh.text(of: oldest)
        #expect(fresh.chapter(book: "GEN", chapter: 1)?.verses.count == 5) // dropped earlier, loads again
        #expect(fresh.cachedTextIDs == Array(ids.suffix(limit - 2)) + [oldest, "GEN"])
        #expect(fresh.cachedTextIDs.count == limit)

        // A dropped book reads the same after it is loaded again.
        #expect(try fresh.text(of: "EXO").chapters == Fixture.store.text(of: "EXO").chapters)
        #expect(fresh.verse(ref("GEN", 1, 1)) == Fixture.store.verse(ref("GEN", 1, 1)))
    }

    @Test func inMemoryTextsAreNeverDropped() throws {
        let index = BibleIndex(edition: Fixture.store.edition, source: Fixture.store.source, books: Fixture.store.books)
        let texts = try Fixture.store.loadAllTexts()
        let memory = BibleStore(index: index, texts: texts)
        for book in memory.books { _ = try memory.text(of: book.id) }
        #expect(memory.cachedTextIDs.isEmpty)
        for text in texts {
            #expect(try memory.text(of: text.id).chapters == text.chapters)
        }
    }

    @Test func concurrentLoadsAreSafe() async throws {
        let fresh = try BibleStore(directory: Fixture.directory)
        let counts = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<32 {
                group.addTask { (try? fresh.loadAllTexts().count) ?? -1 }
            }
            return await group.reduce(into: [Int]()) { $0.append($1) }
        }
        #expect(counts.allSatisfy { $0 == 66 })
    }
}

@Suite struct NavigationTests {
    let store = Fixture.store

    @Test func nextAndPreviousChapterCrossBooks() {
        #expect(store.nextChapter(after: ch("GEN", 1)) == ch("GEN", 2))
        #expect(store.nextChapter(after: ch("GEN", 50)) == ch("EXO", 1))
        #expect(store.previousChapter(before: ch("EXO", 1)) == ch("GEN", 50))
        #expect(store.nextChapter(after: ch("MAL", 4)) == ch("MAT", 1))
        #expect(store.previousChapter(before: ch("MAT", 1)) == ch("MAL", 4))
    }

    @Test func chaptersClampAtBothEnds() {
        #expect(store.previousChapter(before: ch("GEN", 1)) == nil)
        #expect(store.nextChapter(after: ch("REV", 22)) == nil)
        #expect(store.clampedPreviousChapter(before: ch("GEN", 1)) == ch("GEN", 1))
        #expect(store.clampedNextChapter(after: ch("REV", 22)) == ch("REV", 22))
        #expect(store.firstChapter == ch("GEN", 1))
        #expect(store.lastChapter == ch("REV", 22))
    }

    @Test func nextAndPreviousVerse() {
        #expect(store.nextVerse(after: ref("GEN", 1, 1)) == ref("GEN", 1, 2))
        #expect(store.nextVerse(after: ref("GEN", 2, 2)) == ref("GEN", 2, 4))
        #expect(store.previousVerse(before: ref("GEN", 2, 4)) == ref("GEN", 2, 2))
        #expect(store.nextVerse(after: ref("GEN", 1, 5)) == ref("GEN", 2, 1))
        #expect(store.previousVerse(before: ref("GEN", 2, 1)) == ref("GEN", 1, 5))
        #expect(store.previousVerse(before: ref("GEN", 1, 1)) == nil)
        #expect(store.nextVerse(after: ref("REV", 22, 21)) == nil)
        #expect(store.previousVerse(before: ref("REV", 22, 21)) == ref("REV", 22, 20))
        // Gen 50 in the fixture holds only verse 26.
        #expect(store.nextVerse(after: ref("GEN", 50, 26))?.chapterRef == ch("EXO", 1))
    }

    @Test func resolveSnapsToARealVerse() {
        #expect(store.resolve(ref("GEN", 2, 3)) == ref("GEN", 2, 4))
        #expect(store.resolve(ref("GEN", 2, 99)) == ref("GEN", 2, 4))
        #expect(store.resolve(ref("GEN", 99, 1)).chapter == 50)
        #expect(store.firstVerse(of: ch("JHN", 3)) == ref("JHN", 3, 16))
    }

    @Test func canonicalOrder() {
        let refs = [ref("REV", 1, 1), ref("GEN", 2, 1), ref("GEN", 1, 10), ref("MAT", 1, 1), ref("GEN", 1, 2)]
        #expect(refs.sorted() == [ref("GEN", 1, 2), ref("GEN", 1, 10), ref("GEN", 2, 1), ref("MAT", 1, 1), ref("REV", 1, 1)])
        #expect(ref("PSA", 150, 6) < ref("PRO", 1, 1))
        #expect(ch("1JN", 5) < ch("2JN", 1))
    }

    @Test func formatting() {
        #expect(store.format(ref("GEN", 1, 3)) == "Genesis 1:3")
        #expect(store.format(ref("GEN", 1, 3), style: .short) == "Gen 1:3")
        #expect(store.format(ch("PSA", 23)) == "Psalm 23")
        #expect(store.format(ref("PSA", 23, 1)) == "Psalm 23:1")
        #expect(store.format(ch("1CO", 13)) == "1 Corinthians 13")
        #expect(store.format(ch("SNG", 2), style: .short) == "Sng 2")
    }
}
