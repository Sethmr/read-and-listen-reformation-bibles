import Foundation
import Testing
@testable import GenevaCore

/// The French sibling edition (docs/SIBLINGS.md): the Bible Martin 1744 data built by
/// tools/edition_text.py, read from Editions/martin/Bundle in the checkout. The same checks as the
/// Spanish SiblingEditionTests, with the French edition's names, abbreviations, punctuation and
/// numbering (Calvin versification: the psalm titles are verse 1, no chapter titles).
enum MartinEdition {
    static let directory: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Editions/martin/Bundle", isDirectory: true)
    static let present = FileManager.default.fileExists(atPath: directory.appendingPathComponent("bible-index.json").path)
    static let store = try! BibleStore(directory: directory)
}

@Suite(.enabled(if: MartinEdition.present, "Editions/martin/Bundle is not built")) struct MartinEditionTests {
    let store = MartinEdition.store

    @Test func theEditionDescribesItself() {
        #expect(store.books.count == 66)
        #expect(store.edition == "Bible Martin 1744")
        #expect(store.language == "fr")
        #expect(store.searchFold == .accents)
        #expect(store.hasModernLetters == false)
        #expect(store.hasNotes == false)
        #expect(store.books.reduce(0) { $0 + $1.chapterCount } == 1189)
        #expect(store.books.reduce(0) { $0 + $1.verseCounts.reduce(0, +) } == 31_166)
    }

    @Test func namesAndReferencesAreTheEditionsOwn() {
        #expect(store.book("GEN")?.name == "Genèse")
        #expect(store.book("ISA")?.name == "Esaïe")
        #expect(store.book("PSA")?.chapterTitleName == "Psaume")
        #expect(store.book("PSA")?.hasChapterName == true)
        #expect(store.book("JHN")?.hasChapterName == false)
        #expect(store.format(ref("PSA", 23, 1)) == "Psaume 23:1")
        #expect(store.format(ch("JHN", 3)) == "Jean 3")
        #expect(store.format(ref("1CO", 13, 4), style: .short) == "1 Co 13:4")
    }

    @Test func psalmTitlesAreVerseOne() {
        #expect(store.chapter(ch("PSA", 23))?.title == nil)
        #expect(store.chapter(ch("PSA", 23))?.verse(1)?.original == "Psaume de David. L’Eternel est mon berger, je n’aurai point de disette.")
        #expect(store.chapter(ch("PSA", 3))?.verse(1)?.original == "Psaume de David au sujet de sa fuite de devant Absalom son fils.")
        #expect(store.chapter(ch("PSA", 133))?.verse(1)?.original.hasPrefix("Cantique de Mahaloth, de David. ") == true)
    }

    @Test func aVerseSlotTheSourceLeavesEmptyIsLeftOut() {
        #expect(store.lastVerse(of: ch("PSA", 69)) == ref("PSA", 69, 36))
        #expect(store.lastVerse(of: ch("PSA", 102)) == ref("PSA", 102, 28))
    }

    @Test func frenchReferencesParse() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("jn 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("jean 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("Jean 3.16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("1 jean 4:8")?.target == ref("1JN", 4, 8))
        #expect(parser.parse("ps 23")?.target == ref("PSA", 23, 1))
        #expect(parser.parse("psaume 23:4")?.target == ref("PSA", 23, 4))
        #expect(parser.parse("1 co 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("1co 13:4")?.target == ref("1CO", 13, 4))
        #expect(parser.parse("première corinthiens 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("2e rois 2")?.target == ref("2KI", 2, 1))
        #expect(parser.parse("Genèse 1")?.target == ref("GEN", 1, 1))
        #expect(parser.parse("genese 1:3")?.target == ref("GEN", 1, 3))
        #expect(parser.parse("exode 20")?.target == ref("EXO", 20, 1))
        #expect(parser.parse("ésaïe 53")?.target == ref("ISA", 53, 1))
        #expect(parser.parse("esaie 53:5")?.target == ref("ISA", 53, 5))
        #expect(parser.parse("ap 22:21")?.target == ref("REV", 22, 21))
        #expect(parser.parse("apocalypse 1")?.target == ref("REV", 1, 1))
        #expect(parser.parse("ac 2")?.target == ref("ACT", 2, 1))
        #expect(parser.parse("jc 1:5")?.target == ref("JAS", 1, 5))
        #expect(parser.parse("jg 5")?.target == ref("JDG", 5, 1))
        #expect(parser.parse("jude 5")?.target == ref("JUD", 1, 5))
        #expect(parser.parse("hé 11:1")?.target == ref("HEB", 11, 1))
    }

    @Test func englishAbbreviationsAreNotTheEditions() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("rev 1") == nil)
        #expect(parser.parse("matthew 5") == nil)
        // A word, not a reference.
        #expect(parser.parse("amour") == nil)
        #expect(parser.parse("eternel") == nil)
    }

    @Test func searchIgnoresAccents() async throws {
        let search = BibleSearch(store: store)
        let plain = try await search.search("eternel est mon berger")
        #expect(plain.hits.map(\.ref) == [ref("PSA", 23, 1)])
        #expect(plain.hits[0].text[plain.hits[0].range] == "Eternel est mon berger")
        let accented = try await search.search("Éternel est mon berger")
        #expect(accented.hits.map(\.ref) == [ref("PSA", 23, 1)])
        let pere = try await search.search("pere")
        let père = try await search.search("père")
        #expect(pere.totalCount == père.totalCount)
        #expect(pere.totalCount > 500)
    }

    @Test func searchCrossesFrenchPunctuation() async throws {
        let search = BibleSearch(store: store)
        // Genesis 1:3 is "Et Dieu dit : Que la lumière soit ; et la lumière fut.", with a narrow
        // no-break space before the colon and the semicolon.
        let across = try await search.search("dieu dit que la lumiere soit")
        #expect(across.hits.map(\.ref).contains(ref("GEN", 1, 3)))
        let hit = try #require(across.hits.first { $0.ref == ref("GEN", 1, 3) })
        #expect(hit.text[hit.range] == "Dieu dit\u{202F}: Que la lumière soit")
    }

    @Test func searchKeepsWholeWordsAndWordEndings() async throws {
        let search = BibleSearch(store: store)
        let whole = try await search.search("aime")
        for hit in whole.hits.prefix(50) {
            for range in hit.ranges {
                #expect(["aime", "aimé"].contains(hit.text[range].lowercased()))
            }
        }
        let endings = try await search.search("aim*")
        #expect(endings.hits.map(\.ref).contains(ref("JHN", 3, 16)))
        let john = try #require(endings.hits.first { $0.ref == ref("JHN", 3, 16) })
        #expect(john.text[john.range] == "aim")
    }

    @Test func theModelCitesTheEdition() async {
        let store = store
        await MainActor.run {
            let model = AppModel(store: store, saveDirectory: nil)
            #expect(model.citation(for: ref("JHN", 11, 35)).hasSuffix("\nJean 11:35 (Bible Martin 1744)"))
            #expect(model.myNotesExport() == "My notes, Bible Martin 1744\n")
        }
    }
}
