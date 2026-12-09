import Foundation
import Testing
@testable import GenevaCore

@Suite struct PersonalNoteLibraryTests {
    let day = Date(timeIntervalSinceReferenceDate: 86_400)

    @Test func setEditDeleteAndOrder() throws {
        var lib = SavedLibrary()
        lib.setNote("Light first.", for: ref("GEN", 1, 3), date: day)
        lib.setNote("For God so loved", for: ref("JHN", 3, 16), date: day + 10)
        lib.setNote("In the beginning", for: ref("GEN", 1, 1), date: day + 20)
        #expect(lib.notes.map(\.ref) == [ref("GEN", 1, 1), ref("GEN", 1, 3), ref("JHN", 3, 16)])
        #expect(lib.notes(order: .newestFirst).map(\.ref) == [ref("GEN", 1, 1), ref("JHN", 3, 16), ref("GEN", 1, 3)])

        lib.setNote("Light first, then the sun.", for: ref("GEN", 1, 3), date: day + 30)
        let edited = try #require(lib.note(for: ref("GEN", 1, 3)))
        #expect(edited.text == "Light first, then the sun.")
        #expect(edited.created == day && edited.modified == day + 30)
        #expect(lib.notes(order: .newestFirst).first?.ref == ref("GEN", 1, 3))
        #expect(lib.notes.count == 3)

        lib.setNote("  \n\t ", for: ref("GEN", 1, 3))
        #expect(lib.note(for: ref("GEN", 1, 3)) == nil)
        lib.setNote("", for: ref("JHN", 3, 16))
        #expect(lib.notes.map(\.ref) == [ref("GEN", 1, 1)])
        lib.setNote("", for: ref("PSA", 23, 1)) // nothing to delete
        #expect(lib.notes.count == 1)
        lib.removeNote(ref("GEN", 1, 1))
        #expect(lib.notes.isEmpty)
    }

    @Test func textIsKeptAsTyped() {
        var lib = SavedLibrary()
        lib.setNote("  two spaces\nand a line  ", for: ref("GEN", 1, 1))
        #expect(lib.note(for: ref("GEN", 1, 1))?.text == "  two spaces\nand a line  ")
    }

    @Test func searchAndMarks() {
        var lib = SavedLibrary()
        lib.setNote("The LIGHT was good", for: ref("GEN", 1, 4), date: day)
        lib.setNote("darkness and light", for: ref("GEN", 1, 2), date: day + 1)
        lib.setNote("Shepherd", for: ref("PSA", 23, 1), date: day + 2)
        #expect(lib.searchNotes("light").map(\.ref) == [ref("GEN", 1, 2), ref("GEN", 1, 4)])
        #expect(lib.searchNotes("Light", order: .newestFirst).map(\.ref) == [ref("GEN", 1, 2), ref("GEN", 1, 4)])
        #expect(lib.searchNotes("ight was").map(\.ref) == [ref("GEN", 1, 4)])
        #expect(lib.searchNotes("moses").isEmpty)
        #expect(lib.searchNotes("  ").count == 3)
        #expect(lib.notedVerses(in: ch("GEN", 1)) == [2, 4])
        #expect(lib.notedVerses(in: ch("GEN", 2)).isEmpty)
    }

    @Test func roundTrip() throws {
        let dir = Fixture.tempDirectory()
        var lib = SavedLibrary()
        lib.addBookmark(ref("PSA", 23, 1))
        lib.setNote("note", for: ref("GEN", 1, 1))
        try lib.save(to: dir)
        let loaded = SavedLibrary.load(from: dir)
        #expect(loaded == lib)
        #expect(loaded.schemaVersion == SavedLibrary.currentSchemaVersion)
    }

    @Test func migratesAVersionOneFile() throws {
        let dir = Fixture.tempDirectory()
        // Written by the first release: no notes, schema 1, default JSONEncoder dates.
        let v1 = #"""
        {"bookmarks":[{"date":100,"ref":{"book":"JHN","chapter":3,"verse":16}},{"date":50,"ref":{"book":"GEN","chapter":1,"verse":1}}],"highlights":[{"color":"green","date":10,"ref":{"book":"PSA","chapter":23,"verse":1}},{"color":"yellow","date":20,"ref":{"book":"GEN","chapter":1,"verse":3}}],"history":[{"date":30,"ref":{"book":"REV","chapter":22,"verse":20}}],"schemaVersion":1}
        """#
        try Data(v1.utf8).write(to: dir.appendingPathComponent(SavedLibrary.fileName))
        let lib = SavedLibrary.load(from: dir)
        #expect(lib.schemaVersion == SavedLibrary.currentSchemaVersion)
        #expect(lib.notes.isEmpty)
        #expect(lib.bookmarks.map(\.ref) == [ref("JHN", 3, 16), ref("GEN", 1, 1)])
        #expect(lib.bookmarks.map(\.date) == [Date(timeIntervalSinceReferenceDate: 100), Date(timeIntervalSinceReferenceDate: 50)])
        #expect(lib.highlights.map(\.ref) == [ref("GEN", 1, 3), ref("PSA", 23, 1)])
        #expect(lib.highlightColor(for: ref("PSA", 23, 1)) == .green)
        #expect(lib.history.map(\.ref) == [ref("REV", 22, 20)])
        // Nothing was moved aside.
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [SavedLibrary.fileName])
    }

    @Test @MainActor func aVersionOneFileKeepsEverythingWhenANoteIsAdded() throws {
        let dir = Fixture.tempDirectory()
        let v1 = #"{"bookmarks":[{"date":100,"ref":{"book":"JHN","chapter":3,"verse":16}}],"highlights":[{"color":"rose","date":20,"ref":{"book":"GEN","chapter":1,"verse":3}}],"history":[],"schemaVersion":1}"#
        try Data(v1.utf8).write(to: dir.appendingPathComponent(SavedLibrary.fileName))
        let model = try AppModel(dataDirectory: Fixture.directory, saveDirectory: dir)
        model.setNote("Mine", for: ref("GEN", 1, 3))
        let json = try String(contentsOf: dir.appendingPathComponent(SavedLibrary.fileName), encoding: .utf8)
        #expect(json.contains("\"schemaVersion\":\(SavedLibrary.currentSchemaVersion)"))
        let reloaded = SavedLibrary.load(from: dir)
        #expect(reloaded.isBookmarked(ref("JHN", 3, 16)))
        #expect(reloaded.highlightColor(for: ref("GEN", 1, 3)) == .rose)
        #expect(reloaded.note(for: ref("GEN", 1, 3))?.text == "Mine")
    }

    @Test func corruptNotesOrDuplicates() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        try Data(#"{"schemaVersion":2,"bookmarks":[],"notes":"oops"}"#.utf8).write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains { $0.hasPrefix("library.unreadable-") })

        try Data(#"{"schemaVersion":3,"notes":[]}"#.utf8).write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())

        let note = #"{"ref":{"book":"GEN","chapter":1,"verse":1},"text":"%@","created":0,"modified":0}"#
        let dupes = #"{"schemaVersion":2,"notes":["# + note.replacingOccurrences(of: "%@", with: "b") + ","
            + note.replacingOccurrences(of: "%@", with: "a").replacingOccurrences(of: "\"verse\":1", with: "\"verse\":2") + ","
            + note.replacingOccurrences(of: "%@", with: "c") + "]}"
        try Data(dupes.utf8).write(to: url)
        let lib = SavedLibrary.load(from: dir)
        #expect(lib.notes.map(\.ref) == [ref("GEN", 1, 1), ref("GEN", 1, 2)])
        #expect(lib.notes.first?.text == "b")
    }
}

/// A saved file can come back empty three ways. Only undecodable data is moved aside, and only a
/// file that is there but could not be read blocks saving.
@Suite struct SavedFileLoadTests {
    func names(_ dir: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    }

    func setReadable(_ readable: Bool, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: readable ? 0o644 : 0o000], ofItemAtPath: url.path)
    }

    /// A library with a bookmark and a note, written to `dir`.
    func writeGoodLibrary(to dir: URL) throws -> SavedLibrary {
        var good = SavedLibrary()
        good.addBookmark(ref("PSA", 23, 1))
        good.setNote("Mine", for: ref("GEN", 1, 3))
        try good.save(to: dir)
        return good
    }

    @Test func aMissingFileLoadsEmptyAndSavesAsUsual() throws {
        let dir = Fixture.tempDirectory()
        // First launch: the directory may not be there yet either.
        let notMadeYet = dir.appendingPathComponent("not-made-yet", isDirectory: true)
        for directory in [dir, notMadeYet] {
            let url = directory.appendingPathComponent(SavedLibrary.fileName)
            #expect(SavedLibrary.load(from: directory) == SavedLibrary())
            #expect(!JSONFile.isBlocked(url))
            var lib = SavedLibrary()
            lib.addBookmark(ref("PSA", 23, 1))
            try lib.save(to: directory)
            #expect(SavedLibrary.load(from: directory) == lib)
            #expect(try names(directory).filter { $0.hasSuffix(".json") } == [SavedLibrary.fileName])
        }
    }

    @Test func anUnreadableFileIsLeftAloneAndSavesAreBlocked() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        let good = try writeGoodLibrary(to: dir)
        let bytes = try Data(contentsOf: url)
        // No read permission stands in for a file that is locked before the first unlock.
        try setReadable(false, url)
        defer { try? setReadable(true, url) }
        guard (try? Data(contentsOf: url)) == nil else { return } // root reads anything

        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        #expect(try names(dir) == [SavedLibrary.fileName]) // not moved aside
        #expect(JSONFile.isBlocked(url))
        var fresh = SavedLibrary()
        fresh.addBookmark(ref("GEN", 1, 1))
        #expect(throws: SavedFileError.saveBlocked(file: SavedLibrary.fileName)) { try fresh.save(to: dir) }
        // Only that file is held back.
        try ReadingState(position: ref("GEN", 1, 2)).save(to: dir)
        #expect(ReadingState.load(from: dir).position == ref("GEN", 1, 2))

        try setReadable(true, url)
        #expect(try Data(contentsOf: url) == bytes)
        // Readable again, but this session still has not seen it: saving stays blocked.
        #expect(throws: SavedFileError.self) { try fresh.save(to: dir) }
        #expect(try Data(contentsOf: url) == bytes)
        // A load that reads the file gives everything back and lifts the block.
        var loaded = SavedLibrary.load(from: dir)
        #expect(loaded == good)
        loaded.addBookmark(ref("GEN", 1, 1))
        try loaded.save(to: dir)
        #expect(SavedLibrary.load(from: dir) == loaded)
    }

    @Test @MainActor func theAppModelKeepsALibraryItCouldNotRead() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        let good = try writeGoodLibrary(to: dir)
        try setReadable(false, url)
        defer { try? setReadable(true, url) }
        guard (try? Data(contentsOf: url)) == nil else { return } // root reads anything

        let model = try AppModel(dataDirectory: Fixture.directory, saveDirectory: dir)
        #expect(model.library == SavedLibrary())
        model.addBookmark(ref("GEN", 1, 1))
        #expect(model.lastSaveError != nil)
        model.go(to: ref("JHN", 3, 16))
        model.saveNow()

        try setReadable(true, url)
        #expect(SavedLibrary.load(from: dir) == good)
    }

    @Test func anUndecodableFileIsMovedAsideAndSavesWork() throws {
        let dir = Fixture.tempDirectory()
        let url = dir.appendingPathComponent(SavedLibrary.fileName)
        let junk = Data(#"{"schemaVersion":2,"bookm"#.utf8)
        try junk.write(to: url)
        #expect(SavedLibrary.load(from: dir) == SavedLibrary())
        let all = try names(dir)
        #expect(all.count == 1)
        let kept = try #require(all.first { $0.hasPrefix("library.unreadable-") })
        #expect(try Data(contentsOf: dir.appendingPathComponent(kept)) == junk)
        #expect(!JSONFile.isBlocked(url))

        var lib = SavedLibrary()
        lib.addBookmark(ref("PSA", 23, 1))
        try lib.save(to: dir)
        #expect(SavedLibrary.load(from: dir) == lib)
        #expect(try names(dir) == [SavedLibrary.fileName, kept].sorted())
    }
}

@MainActor @Suite struct MyNotesAppModelTests {
    func makeModel(_ dir: URL) throws -> AppModel {
        try AppModel(dataDirectory: Fixture.directory, saveDirectory: dir)
    }

    @Test func notesPersistAndMarkTheMargin() throws {
        let dir = Fixture.tempDirectory()
        let model = try makeModel(dir)
        model.setNote("L", for: ref("GEN", 1, 3))
        #expect(model.contentRevision == 1) // a mark appears
        model.setNote("Light", for: ref("GEN", 1, 3))
        #expect(model.contentRevision == 1) // typing does not re-typeset
        model.setNote("Light", for: ref("GEN", 1, 3))
        model.setNote("Darkness", for: ref("GEN", 1, 2))
        #expect(model.contentRevision == 2)
        #expect(model.notedVerses(in: ch("GEN", 1)) == [2, 3])
        #expect(model.note(for: ref("GEN", 1, 3))?.text == "Light")

        let reopened = try makeModel(dir)
        #expect(reopened.note(for: ref("GEN", 1, 3))?.text == "Light")
        #expect(reopened.myNotes(order: .bibleOrder).map(\.ref) == [ref("GEN", 1, 2), ref("GEN", 1, 3)])

        model.deleteNote(ref("GEN", 1, 2))
        #expect(model.contentRevision == 3)
        model.setNote(" ", for: ref("GEN", 1, 3))
        #expect(model.contentRevision == 4)
        model.deleteNote(ref("GEN", 1, 3))
        #expect(model.contentRevision == 4)
        #expect(try makeModel(dir).myNotes().isEmpty)
    }

    @Test func searchAndOrder() throws {
        let model = try makeModel(Fixture.tempDirectory())
        model.setNote("first light", for: ref("JHN", 3, 16))
        model.setNote("Light again", for: ref("GEN", 1, 3))
        model.setNote("waters", for: ref("GEN", 1, 2))
        #expect(model.searchMyNotes("LIGHT", order: .bibleOrder).map(\.ref) == [ref("GEN", 1, 3), ref("JHN", 3, 16)])
        #expect(model.searchMyNotes("light").map(\.ref).count == 2)
        #expect(model.myNotes(order: .bibleOrder).map(\.ref) == [ref("GEN", 1, 2), ref("GEN", 1, 3), ref("JHN", 3, 16)])
        let newest = model.myNotes(order: .newestFirst)
        #expect(newest.count == 3)
        #expect(zip(newest, newest.dropFirst()).allSatisfy { $0.modified >= $1.modified })
    }

    @Test func exportAsPlainText() throws {
        let model = try makeModel(Fixture.tempDirectory())
        #expect(model.myNotesExport() == "My notes, Geneva Bible, 1599\n")
        model.setNote("Light before the sun.", for: ref("GEN", 1, 3))
        model.setNote("Two lines\nof note", for: ref("PSA", 23, 1))
        #expect(model.myNotesExport() == """
            My notes, Geneva Bible, 1599

            Genesis 1:3
            \u{201C}Then God said, Let there be light: And there was light.\u{201D}
            Light before the sun.

            Psalm 23:1
            \u{201C}The Lord is my shepheard, I shall not want.\u{201D}
            Two lines
            of note

            """)
    }
}
