import Foundation
import Testing
@testable import GenevaCore

/// The first sibling edition (docs/SIBLINGS.md): the Reina-Valera 1865 data built by
/// tools/edition_text.py, read from Editions/reinavalera/Bundle in the checkout. These check the
/// things an edition's data can change: the names, the abbreviations typed in search, the word
/// for one psalm, psalm titles, and search that ignores accents.
enum Sibling {
    static let directory: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Editions/reinavalera/Bundle", isDirectory: true)
    static let present = FileManager.default.fileExists(atPath: directory.appendingPathComponent("bible-index.json").path)
    static let store = try! BibleStore(directory: directory)
}

@Suite(.enabled(if: Sibling.present, "Editions/reinavalera/Bundle is not built")) struct SiblingEditionTests {
    let store = Sibling.store

    @Test func theEditionDescribesItself() {
        #expect(store.books.count == 66)
        #expect(store.edition == "Reina-Valera 1865")
        #expect(store.language == "es")
        #expect(store.searchFold == .accents)
        #expect(store.hasModernLetters == false)
        #expect(store.hasNotes == false)
        #expect(store.books.reduce(0) { $0 + $1.chapterCount } == 1189)
        #expect(store.books.reduce(0) { $0 + $1.verseCounts.reduce(0, +) } == 31_098)
    }

    @Test func namesAndReferencesAreTheEditionsOwn() {
        #expect(store.book("GEN")?.name == "Génesis")
        #expect(store.book("PSA")?.chapterTitleName == "Salmo")
        #expect(store.book("PSA")?.hasChapterName == true)
        #expect(store.book("JHN")?.hasChapterName == false)
        #expect(store.format(ref("PSA", 23, 1)) == "Salmo 23:1")
        #expect(store.format(ch("JHN", 3)) == "Juan 3")
        #expect(store.format(ref("1CO", 13, 4), style: .short) == "1 Co 13:4")
    }

    @Test func psalmTitlesAreChapterTitles() {
        #expect(store.chapter(ch("PSA", 23))?.title == "Salmo de David.")
        #expect(store.chapter(ch("PSA", 23))?.verse(1)?.original == "Jehová es mi pastor; no me faltará.")
        #expect(store.chapter(ch("PSA", 1))?.title == nil)
        #expect(store.chapter(ch("JHN", 3))?.title == nil)
    }

    @Test func aVerseSlotTheSourceLeavesEmptyIsLeftOut() {
        #expect(store.lastVerse(of: ch("1CH", 3)) == ref("1CH", 3, 23))
        #expect(store.lastVerse(of: ch("PSA", 13)) == ref("PSA", 13, 5))
    }

    @Test func spanishReferencesParse() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("jn 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("juan 3:16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("Juan 3.16")?.target == ref("JHN", 3, 16))
        #expect(parser.parse("sal 23")?.target == ref("PSA", 23, 1))
        #expect(parser.parse("salmo 23:4")?.target == ref("PSA", 23, 4))
        #expect(parser.parse("1 co 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("1co 13:4")?.target == ref("1CO", 13, 4))
        #expect(parser.parse("primera corintios 13")?.target == ref("1CO", 13, 1))
        #expect(parser.parse("Génesis 1")?.target == ref("GEN", 1, 1))
        #expect(parser.parse("genesis 1:3")?.target == ref("GEN", 1, 3))
        #expect(parser.parse("éxodo 20")?.target == ref("EXO", 20, 1))
        #expect(parser.parse("josué 1")?.target == ref("JOS", 1, 1))
        #expect(parser.parse("ap 22:21")?.target == ref("REV", 22, 21))
        #expect(parser.parse("apocalipsis 1")?.target == ref("REV", 1, 1))
        #expect(parser.parse("hch 2")?.target == ref("ACT", 2, 1))
        #expect(parser.parse("stg 1:5")?.target == ref("JAS", 1, 5))
        #expect(parser.parse("jue 5")?.target == ref("JDG", 5, 1))
        #expect(parser.parse("judas 5")?.target == ref("JUD", 1, 5))
    }

    @Test func englishAbbreviationsAreNotTheEditions() {
        let parser = ReferenceParser(store: store)
        #expect(parser.parse("rev 1") == nil)
        #expect(parser.parse("matthew 5") == nil)
        // A word, not a reference.
        #expect(parser.parse("amor") == nil)
        #expect(parser.parse("jehová") == nil)
    }

    @Test func searchIgnoresAccents() async throws {
        let search = BibleSearch(store: store)
        let plain = try await search.search("jehova es mi pastor")
        #expect(plain.hits.map(\.ref) == [ref("PSA", 23, 1)])
        #expect(plain.hits[0].text[plain.hits[0].range] == "Jehová es mi pastor")
        let accented = try await search.search("Jehová es mi pastor")
        #expect(accented.hits.map(\.ref) == [ref("PSA", 23, 1)])
        let senor = try await search.search("senor")
        let señor = try await search.search("Señor")
        #expect(senor.totalCount == señor.totalCount)
        #expect(senor.totalCount > 1000)
    }

    @Test func searchStartsWordsAfterSpanishMarksAndCrossesPunctuation() async throws {
        let search = BibleSearch(store: store)
        // Psalm 119:9 opens "¿Con qué limpiará el mozo su camino? cuando guardare tu palabra."
        let opening = try await search.search("con que limpiara")
        #expect(opening.hits.map(\.ref).contains(ref("PSA", 119, 9)))
        let hit = try #require(opening.hits.first { $0.ref == ref("PSA", 119, 9) })
        #expect(hit.text[hit.range] == "Con qué limpiará")
        let across = try await search.search("su camino cuando guardare")
        #expect(across.hits.map(\.ref) == [ref("PSA", 119, 9)])
        #expect(across.hits[0].text[across.hits[0].range] == "su camino? cuando guardare")
    }

    @Test func searchKeepsWholeWordsAndWordEndings() async throws {
        let search = BibleSearch(store: store)
        let whole = try await search.search("amo")
        for hit in whole.hits.prefix(50) {
            for range in hit.ranges {
                #expect(["amo", "amó"].contains(hit.text[range].lowercased()))
            }
        }
        let endings = try await search.search("unigenit*")
        #expect(endings.hits.map(\.ref).contains(ref("JHN", 3, 16)))
        let john = try #require(endings.hits.first { $0.ref == ref("JHN", 3, 16) })
        #expect(john.text[john.range] == "unigénit")
        // v and u, j and i are different letters here, unlike in the 1599 English.
        let vino = try await search.search("vino")
        for hit in vino.hits.prefix(20) {
            #expect(hit.text[hit.range].lowercased() == "vino")
        }
    }

    /// The Bible is read off the main actor (this suite's `store`, made before the hop below): reading
    /// 66 books there would hold up the other suites' main-actor timers, and one of them is a debounce.
    @Test func theModelCitesTheEdition() async {
        let store = store
        await MainActor.run {
            let model = AppModel(store: store, saveDirectory: nil)
            #expect(model.citation(for: ref("JHN", 11, 35)).hasSuffix("\nJuan 11:35 (Reina-Valera 1865)"))
            #expect(model.myNotesExport() == "My notes, Reina-Valera 1865\n")
        }
    }
}
