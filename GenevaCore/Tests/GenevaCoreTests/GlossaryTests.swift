import Foundation
import Testing
@testable import GenevaCore

/// The glossary tools/build_glossary.py wrote for the English edition.
private let glossary: Glossary = {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return Glossary.load(from: root.appendingPathComponent("Geneva/Resources"))!
}()

private func meaning(_ word: String, _ verse: VerseRef? = nil) -> String? {
    glossary.entry(for: word, in: verse)?.meaning
}

@Suite struct GlossaryTests {
    @Test func wordsAreLookedUpWithoutTheirPunctuation() {
        #expect(Glossary.normalize("Wot,") == "wot")
        #expect(Glossary.normalize("\u{201C}Sith") == "sith")
        #expect(Glossary.normalize("(bewray)") == "bewray")
        #expect(Glossary.normalize("’twas’") == "twas")
        #expect(Glossary.normalize("12") == "")
        #expect(Glossary.normalize("") == "")
    }

    @Test func theListIsThereInOrderOfUse() {
        #expect(glossary.entries.count >= 250)
        #expect(glossary.entries.map(\.count) == glossary.entries.map(\.count).sorted(by: >))
        #expect(glossary.entries.allSatisfy { $0.count > 0 && !$0.meaning.isEmpty && !$0.forms.isEmpty })
        #expect(glossary.entries.allSatisfy { $0.forms.allSatisfy { Glossary.normalize($0) == $0 } })
    }

    @Test func oldWordsAndTheirForms() {
        #expect(meaning("wot") == "know")
        #expect(meaning("Wote") == "know")
        #expect(meaning("wist") == "knew")
        #expect(meaning("Sith") == "since")
        #expect(meaning("bewrayeth") == "reveal, give away")
        #expect(meaning("holpen") == "helped")
        #expect(meaning("astonied") == "stunned, dismayed")
        #expect(meaning("kine") == "cows")
        #expect(meaning("twaine;") == "two")
    }

    @Test func inflectionsTheListDoesNotHold() {
        // Neither is in the 1599 text; both are the forms the old verb takes.
        #expect(meaning("wotteth") == "know")
        #expect(meaning("wottest") == "know")
        #expect(meaning("bewrayed") == "reveal, give away")
        #expect(meaning("contemneth") == "despise, scorn")
        // Not a verb marked to inflect: "folding" is not a sheepfold, "whited" not a whit.
        #expect(meaning("folding") == nil)
        #expect(meaning("whited") == nil)
    }

    @Test func bothSpellingsFindTheWord() {
        // The 1599 spelling and the "Modern letters" one.
        #expect(meaning("unleavened") == "made without yeast")
        #expect(meaning("vnleauened") == "made without yeast")
        #expect(meaning("privily") == "secretly")
        #expect(meaning("priuily") == "secretly")
    }

    @Test func aSenseLimitedToSomeVersesIsUsedOnlyThere() {
        #expect(meaning("draught", ref("MAT", 15, 17)) == "privy, drain")
        #expect(meaning("draught", ref("LUK", 5, 4)) == "a haul of fish")
        #expect(meaning("draught") == "a haul of fish")
        #expect(meaning("earing", ref("GEN", 45, 6)) == "ploughing")
        #expect(meaning("earing", ref("JOB", 42, 11)) == nil)     // an earring there
        #expect(meaning("eared", ref("DEU", 21, 4)) == "ploughed")
        #expect(meaning("eared", ref("EXO", 9, 31)) == "in the ear, with grain formed")
        #expect(meaning("faine", ref("LUK", 15, 16)) == "gladly")
        #expect(meaning("faine", ref("LUK", 20, 20)) == "pretend")
        #expect(meaning("earnest", ref("2CO", 1, 22)) == "a pledge, a first payment")
        #expect(meaning("earnest", ref("ACT", 12, 5)) == nil)
    }

    @Test func ordinaryWordsAreNotInIt() {
        for word in ["the", "love", "Lord", "", "—", "Jerusalem", "wotan"] {
            #expect(glossary.entry(for: word) == nil, "\(word)")
        }
    }

    @Test func theFallbackFindsNothingItShouldNotInTheText() throws {
        // Every word of the text, both spellings: a word that is not one of an entry's forms
        // must not be matched by taking an ending off, except the ones listed here.
        var forms = Set<String>()
        var words = Set<String>()
        for entry in glossary.entries { forms.formUnion(entry.forms) }
        for book in Fixture.store.books {
            for c in 1...book.chapterCount {
                for verse in Fixture.store.chapter(ChapterRef(book: book.id, chapter: c))?.verses ?? [] {
                    for text in [verse.original, verse.modern ?? verse.original] {
                        for w in text.split(separator: " ") { words.insert(Glossary.normalize(String(w))) }
                    }
                }
            }
        }
        let guessed = words.subtracting(forms).filter { glossary.entry(for: $0) != nil }
        #expect(guessed == allowedGuesses, "\(guessed.subtracting(allowedGuesses).sorted())")
    }
}

/// Words of the text that the glossary finds only by taking an ending off, each checked by hand
/// to be the same word in the same sense.
let allowedGuesses: Set<String> = []

@Suite struct GlossaryFileTests {
    @Test func aFileThisVersionCannotReadGivesNoGlossary() {
        #expect(Glossary.decode(Data("{}".utf8)) == nil)
        #expect(Glossary.decode(Data(#"{"schemaVersion":2,"entries":[]}"#.utf8)) == nil)
        // An entry with a verse limit this version cannot read is left out, not shown everywhere.
        let json = #"{"schemaVersion":1,"entries":[{"word":"a","meaning":"x","forms":["aaa"],"verses":["GEN one"]},{"word":"b","meaning":"y","forms":["bbb"]}]}"#
        let g = Glossary.decode(Data(json.utf8))
        #expect(g?.entries.map(\.word) == ["b"])
    }

    @Test func noFileNoGlossary() {
        #expect(Glossary.load(from: Fixture.tempDirectory()) == nil)
        // The bundled test data is the English text without a glossary file, like a sibling's.
        #expect(Glossary.load(from: Fixture.directory) == nil)
    }
}
