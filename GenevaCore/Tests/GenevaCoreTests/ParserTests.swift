import Foundation
import Testing
@testable import GenevaCore

@Suite struct ReferenceParserTests {
    static let parser = ReferenceParser(store: Fixture.store)

    /// input, book, chapter, verse (nil: whole chapter)
    static let accepted: [(String, String, Int, Int?)] = [
        ("John 3:16", "JHN", 3, 16),
        ("jn 3:16", "JHN", 3, 16),
        ("JN 3:16", "JHN", 3, 16),
        ("  john   3 : 16 ", "JHN", 3, 16),
        ("jhn 3.16", "JHN", 3, 16),
        ("joh 3", "JHN", 3, nil),
        ("1 cor 13", "1CO", 13, nil),
        ("1cor 13", "1CO", 13, nil),
        ("1 Corinthians 13:1", "1CO", 13, 1),
        ("I Cor 13", "1CO", 13, nil),
        ("first corinthians 13", "1CO", 13, nil),
        ("ps 23", "PSA", 23, nil),
        // As dictation types them.
        ("John chapter 3 verse 16", "JHN", 3, 16),
        ("john three sixteen", "JHN", 3, 16),
        ("Psalm twenty-three", "PSA", 23, nil),
        ("psalm twenty three verse one", "PSA", 23, 1),
        ("first Corinthians chapter thirteen", "1CO", 13, nil),
        ("Psalm 23", "PSA", 23, nil),
        ("psalms 23:1", "PSA", 23, 1),
        ("Psalm 119:105", "PSA", 119, 105),
        ("psa 119.105", "PSA", 119, 105),
        ("song 2", "SNG", 2, nil),
        ("Song of Solomon 2:1", "SNG", 2, 1),
        ("rev 22 21", "REV", 22, 21),
        ("Revelation 22:20", "REV", 22, 20),
        ("re 22", "REV", 22, nil),
        ("1jn 4.8", "1JN", 4, 8),
        ("1 john 4:8", "1JN", 4, 8),
        ("1 Jn. 4:8", "1JN", 4, 8),
        ("gen", "GEN", 1, nil),
        ("Genesis", "GEN", 1, nil),
        ("gen 1:3", "GEN", 1, 3),
        ("Gen. 1:3", "GEN", 1, 3),
        ("gene 50", "GEN", 50, nil),
        ("ex 1:1", "EXO", 1, 1),
        ("exod 1", "EXO", 1, nil),
        ("deut 6", "DEU", 6, nil),
        ("is 53", "ISA", 53, nil),
        ("matt 5", "MAT", 5, nil),
        ("mk 1", "MRK", 1, nil),
        ("phil 4", "PHP", 4, nil),
        ("philem 1", "PHM", 1, nil),
        ("jude 5", "JUD", 1, 5),
        ("john 3:16-18", "JHN", 3, 16),
        ("revelation", "REV", 1, nil),
        ("lamentations 3", "LAM", 3, nil),
        ("2 kings 2", "2KI", 2, nil),
    ]

    static let rejected: [String] = [
        "",
        "   ",
        "love",
        "loue",
        "the lord is my shepherd",
        "is",
        "am",
        "jo 3",
        "ph 2",
        "3:16",
        "john 22",
        "gen 51",
        "gen 0",
        "gen 2:3",
        "gen 1:6",
        "ps 151",
        "rev 23",
        "4 john 1",
        "xyz 1",
        "john 3:16 love",
        // Number words stay words outside a reference.
        "love one another",
        "one",
    ]

    @Test(arguments: accepted.indices)
    func accepts(_ i: Int) throws {
        let (input, book, chapter, verse) = Self.accepted[i]
        let parsed = try #require(Self.parser.parse(input), "\(input)")
        #expect(parsed.chapter == ChapterRef(book: book, chapter: chapter), "\(input)")
        #expect(parsed.verse == verse, "\(input)")
        if let verse { #expect(parsed.target == VerseRef(book: book, chapter: chapter, verse: verse)) }
    }

    @Test(arguments: rejected)
    func rejects(_ input: String) {
        #expect(Self.parser.parse(input) == nil, "\(input)")
    }

    @Test func tableIsLargeEnough() {
        #expect(Self.accepted.count + Self.rejected.count >= 40)
    }

    @Test func wholeChapterTargetsItsFirstRealVerse() throws {
        let parsed = try #require(Self.parser.parse("john 3"))
        #expect(parsed.target == VerseRef(book: "JHN", chapter: 3, verse: 16))
    }
}
