import Foundation
import Testing
@testable import GenevaCore

/// The Italian sibling edition (docs/SIBLINGS.md): the Diodati data built by tools/edition_text.py,
/// read from Editions/diodati/Bundle in the checkout. The Spanish twin is SiblingEditionTests.swift.
enum Diodati {
    static let directory: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Editions/diodati/Bundle", isDirectory: true)
    static let present = FileManager.default.fileExists(atPath: directory.appendingPathComponent("bible-index.json").path)
    static let store = try! BibleStore(directory: directory)
}

@Suite(.enabled(if: Diodati.present, "Editions/diodati/Bundle is not built")) struct DiodatiEditionTests {
    let store = Diodati.store

    @Test func theEditionDescribesItself() {
        #expect(store.books.count == 66)
        #expect(store.edition == "Bibbia Diodati")
        #expect(store.language == "it")
        #expect(store.searchFold == .accents)
        #expect(store.hasModernLetters == false)
        #expect(store.hasNotes == false)
        #expect(store.books.reduce(0) { $0 + $1.chapterCount } == 1189)
        #expect(store.books.reduce(0) { $0 + $1.verseCounts.reduce(0, +) } == 31_095)
    }

    @Test func namesAndReferencesAreTheEditionsOwn() {
        #expect(store.book("GEN")?.name == "Genesi")
        #expect(store.book("JOS")?.name == "Giosuè")
        #expect(store.book("PSA")?.chapterTitleName == "Salmo")
        #expect(store.book("PSA")?.hasChapterName == true)
        #expect(store.book("JHN")?.hasChapterName == false)
        #expect(store.format(ref("PSA", 23, 1)) == "Salmo 23:1")
        #expect(store.format(ch("JHN", 3)) == "Giovanni 3")
        #expect(store.format(ref("1CO", 13, 4), style: .short) == "1 Cor 13:4")
    }

    @Test func psalmTitlesAreChapterTitles() {
        #expect(store.chapter(ch("PSA", 23))?.title == "Salmo di Davide")
        #expect(store.chapter(ch("PSA", 23))?.verse(1)?.original == "Il Signore è il mio pastore: nulla mi mancherà.")
        #expect(store.chapter(ch("PSA", 1))?.title == nil)
        #expect(store.chapter(ch("JHN", 3))?.title == nil)
    }

    @Test func theEditionKeepsItsOwnVerseNumbers() {
        // Psalm 13 has six verses here and five in the English app; Malachi has four chapters, as in Italian Bibles.
        #expect(store.lastVerse(of: ch("PSA", 13)) == ref("PSA", 13, 6))
        #expect(store.book("MAL")?.chapterCount == 4)
    }

    @Test func theTextIsCleaned() {
        // Printed drop-caps lowered, a capitals inscription kept, a typing slip corrected (docs/siblings/diodati-corrections.md).
        #expect(store.chapter(ch("GEN", 1))?.verse(1)?.original == "Nel principio Iddio creò il cielo e la terra.")
        #expect(store.chapter(ch("MRK", 15))?.verse(26)?.original.hasSuffix("in questa maniera: IL RE DE' GIUDEI.") == true)
        #expect(store.chapter(ch("GEN", 45))?.verse(13)?.original.hasPrefix("Rapportate adunque a mio padre") == true)
    }

    @Test func italianReferencesParse() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("gv 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("giovanni 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("Giovanni 3.16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("sal 23")?.target == ref("PSA", 23, 1))
        #expect(parser.parse("salmo 23:4")?.target == ref("PSA", 23, 4))
        #expect(parser.parse("1 cor 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("1cor 13:4")?.target == ref("1CO", 13, 4))
        #expect(parser.parse("prima corinzi 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("i samuele 3")?.target == ref("1SA", 3, 1))
        #expect(parser.parse("secondo re 2")?.target == ref("2KI", 2, 1))
        #expect(parser.parse("Genesi 1")?.target == ref("GEN", 1, 1))
        #expect(parser.parse("gen 1:3")?.target == ref("GEN", 1, 3))
        #expect(parser.parse("es 20")?.target == ref("EXO", 20, 1))
        #expect(parser.parse("giosue 1")?.target == ref("JOS", 1, 1))
        #expect(parser.parse("ap 22:21")?.target == ref("REV", 22, 21))
        #expect(parser.parse("apocalisse 1")?.target == ref("REV", 1, 1))
        #expect(parser.parse("at 2")?.target == ref("ACT", 2, 1))
        #expect(parser.parse("gc 1:5")?.target == ref("JAS", 1, 5))
        #expect(parser.parse("gdc 5")?.target == ref("JDG", 5, 1))
        #expect(parser.parse("gna 1")?.target == ref("JON", 1, 1))
        #expect(parser.parse("gd 5")?.target == ref("JUD", 1, 5))
        #expect(parser.parse("1 croniche 1")?.target == ref("1CH", 1, 1))
    }

    @Test func englishAbbreviationsAreNotTheEditions() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("rev 1") == nil)
        #expect(parser.parse("matthew 5") == nil)
        // A word, not a reference.
        #expect(parser.parse("amore") == nil)
        #expect(parser.parse("signore") == nil)
    }

    @Test func searchIgnoresAccents() async throws {
        let search = BibleSearch(store: store)
        let plain = try await search.search("perciocche iddio ha tanto amato")
        #expect(plain.hits.map(\.ref) == [ref("JHN", 3, 16)])
        #expect(plain.hits[0].text[plain.hits[0].range] == "Perciocchè Iddio ha tanto amato")
        let accented = try await search.search("Perciocchè Iddio ha tanto amato")
        #expect(accented.hits.map(\.ref) == [ref("JHN", 3, 16)])
        let mose = try await search.search("mose")
        let mosè = try await search.search("Mosè")
        #expect(mose.totalCount == mosè.totalCount)
        #expect(mose.totalCount > 500)
    }

    @Test func searchKeepsWholeWordsAndWordEndings() async throws {
        let search = BibleSearch(store: store)
        let whole = try await search.search("amo")
        for hit in whole.hits.prefix(50) {
            for range in hit.ranges {
                #expect(["amo", "amò"].contains(hit.text[range].lowercased()))
            }
        }
        let endings = try await search.search("unigenit*")
        #expect(endings.hits.map(\.ref).contains(ref("JHN", 3, 16)))
        let john = try #require(endings.hits.first { $0.ref == ref("JHN", 3, 16) })
        #expect(john.text[john.range] == "unigenit")
    }

    @Test func theModelCitesTheEdition() async {
        let store = store
        await MainActor.run {
            let model = AppModel(store: store, saveDirectory: nil)
            #expect(model.citation(for: ref("JHN", 11, 35)).hasSuffix("\nGiovanni 11:35 (Bibbia Diodati)"))
            #expect(model.myNotesExport() == "My notes, Bibbia Diodati\n")
        }
    }
}
