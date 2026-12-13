import Foundation

/// A reference a person typed, checked against the store.
public struct ParsedReference: Sendable, Hashable {
    public let chapter: ChapterRef
    /// nil when only a book or chapter was typed.
    public let verse: Int?
    /// Where to go: the verse, or the chapter's first verse.
    public let target: VerseRef
}

/// Turns typed text ("jn 3:16", "1 cor 13", "ps 23", "rev 22 21", "gen") into a reference.
/// Returns nil for anything that is not one, so the caller can fall back to a word search.
public struct ReferenceParser: Sendable {
    public let store: BibleStore
    private let exact: [String: String]
    private let names: [(alias: String, book: String)]
    private let ordinals: [String: String]

    public init(store: BibleStore) {
        self.store = store
        self.ordinals = store.ordinals ?? Self.ordinalWords
        var exact: [String: String] = [:]
        var names: [(String, String)] = []
        for book in store.books {
            // An edition that lists its own abbreviations uses only those; the English index
            // lists none and takes the built-in English ones and the book ids ("rev", "ezr"),
            // which are English abbreviations too.
            var aliases = (book.aliases?.map(Self.key) ?? Self.commonAliases[book.id]) ?? []
            aliases.append(Self.key(book.name))
            aliases.append(Self.key(book.abbrev))
            if book.aliases == nil { aliases.append(book.id.lowercased()) }
            for a in aliases where !a.isEmpty {
                if exact[a] == nil { exact[a] = book.id }
                names.append((a, book.id))
            }
        }
        self.exact = exact
        self.names = names
    }

    public func parse(_ input: String) -> ParsedReference? {
        var s = Self.plain(input.lowercased()).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 40 else { return nil }
        s = Self.dictated(s)
        s = s.replacing(#/(\d)\s*[.,]\s*(\d)/#) { "\($0.output.1):\($0.output.2)" }
        s = s.replacingOccurrences(of: ".", with: " ")
        s = s.replacing(#/\s+/#, with: " ").trimmingCharacters(in: .whitespaces)
        s = s.replacing(#/\s*:\s*/#, with: ":")

        // Book name, optional chapter, optional verse (":" or space), optional range end (ignored).
        let pattern = #/(.*?[a-z])\s*(\d+)?(?:\s*[:\s]\s*(\d+))?(?:\s*[-–]\s*\d+)?/#
        guard let m = s.wholeMatch(of: pattern) else { return nil }
        let namePart = String(m.output.1)
        let first = m.output.2.flatMap { Int($0) }
        let second = m.output.3.flatMap { Int($0) }

        guard let bookID = resolveBook(namePart, hasNumber: first != nil),
              let book = store.book(bookID) else { return nil }

        var chapterNumber = first ?? 1
        var verseNumber = second
        // "Jude 5" means verse 5 of a one-chapter book.
        if book.chapterCount == 1, let first, second == nil, first > 1, !s.contains(":") {
            chapterNumber = 1
            verseNumber = first
        }
        guard chapterNumber >= 1, chapterNumber <= book.chapterCount else { return nil }
        let chapterRef = ChapterRef(book: bookID, chapter: chapterNumber)

        if let v = verseNumber {
            if let ch = store.chapter(chapterRef) {
                guard ch.verse(v) != nil else { return nil }
            } else {
                guard v >= 1, v <= book.verseCounts[chapterNumber - 1] else { return nil }
            }
            return ParsedReference(chapter: chapterRef, verse: v,
                                   target: VerseRef(book: bookID, chapter: chapterNumber, verse: v))
        }
        return ParsedReference(chapter: chapterRef, verse: nil, target: store.firstVerse(of: chapterRef))
    }

    private func resolveBook(_ raw: String, hasNumber: Bool) -> String? {
        var tokens = raw.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }
        if tokens.count > 1, let n = ordinals[tokens[0]] {
            tokens[0] = n
        }
        let key = Self.key(tokens.joined())
        let letters = key.filter(\.isLetter).count
        // Without a chapter number, short words like "is" or "am" must stay word searches.
        guard letters >= (hasNumber ? 1 : 3) else { return nil }
        if let id = exact[key] { return id }
        guard letters >= 2 else { return nil }
        let candidates = Set(names.filter { $0.alias.hasPrefix(key) }.map(\.book))
        return candidates.count == 1 ? candidates.first : nil
    }

    static func key(_ s: String) -> String {
        plain(s.lowercased()).filter { $0.isLetter || $0.isNumber }
    }

    /// Accents off ("génesis" and "genesis" are one name), so a book can be typed either way.
    static func plain(_ s: String) -> String {
        s.utf8.allSatisfy { $0 < 128 } ? s : s.folding(options: .diacriticInsensitive, locale: nil)
    }

    /// What dictation types for a spoken reference: "john chapter 3 verse 16", "john three
    /// sixteen", "psalm twenty-three". The words "chapter" and "verse" (in the four editions'
    /// languages) go, and English number words up to 99 become digits after a book name. Text
    /// that is not a reference afterwards still fails to parse and stays a word search.
    static func dictated(_ s: String) -> String {
        let words = s.replacingOccurrences(of: "-", with: " ").split(separator: " ").map(String.init)
        guard words.contains(where: { fillers.contains($0) || numberWords[$0] != nil }) else { return s }
        let kept = words.filter { !fillers.contains($0) }
        var out: [String] = []
        var i = 0
        while i < kept.count {
            // A number word only after the book's name, so a leading word is never a number.
            if !out.isEmpty, let value = numberWords[kept[i]] {
                var n = value
                if value >= 20, i + 1 < kept.count, let unit = numberWords[kept[i + 1]], unit < 10 {
                    n += unit
                    i += 1
                }
                out.append(String(n))
            } else {
                out.append(kept[i])
            }
            i += 1
        }
        return out.joined(separator: " ")
    }

    private static let fillers: Set<String> = ["chapter", "verse", "verses", "chapitre", "verset", "versets",
                                               "capitulo", "versiculo", "versiculos", "capitolo", "versetto", "versetti"]

    private static let numberWords: [String: Int] = {
        let units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                     "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        var table: [String: Int] = [:]
        for (i, w) in units.enumerated() { table[w] = i + 1 }
        for (i, w) in tens.enumerated() { table[w] = (i + 2) * 10 }
        return table
    }()

    private static let ordinalWords: [String: String] = [
        "1": "1", "2": "2", "3": "3", "i": "1", "ii": "2", "iii": "3",
        "first": "1", "second": "2", "third": "3", "1st": "1", "2nd": "2", "3rd": "3",
    ]

    private static let commonAliases: [String: [String]] = [
        "GEN": ["gen", "ge", "gn", "genesis"],
        "EXO": ["exo", "ex", "exod", "exodus"],
        "LEV": ["lev", "le", "lv", "leviticus"],
        "NUM": ["num", "nu", "nm", "nb", "numbers"],
        "DEU": ["deu", "deut", "de", "dt", "deuteronomy"],
        "JOS": ["jos", "josh", "jsh", "joshua"],
        "JDG": ["jdg", "judg", "jg", "jdgs", "judges"],
        "RUT": ["rut", "ru", "rth", "ruth"],
        "1SA": ["1sa", "1sam", "1sm", "1samuel"],
        "2SA": ["2sa", "2sam", "2sm", "2samuel"],
        "1KI": ["1ki", "1kgs", "1kg", "1kin", "1kings"],
        "2KI": ["2ki", "2kgs", "2kg", "2kin", "2kings"],
        "1CH": ["1ch", "1chr", "1chron", "1chronicles"],
        "2CH": ["2ch", "2chr", "2chron", "2chronicles"],
        "EZR": ["ezr", "ezra"],
        "NEH": ["neh", "ne", "nehemiah"],
        "EST": ["est", "esth", "es", "esther"],
        "JOB": ["job", "jb"],
        "PSA": ["psa", "ps", "psalm", "psalms", "pss", "psm", "pslm"],
        "PRO": ["pro", "prov", "pr", "prv", "proverbs"],
        "ECC": ["ecc", "eccl", "eccles", "ec", "qoh", "ecclesiastes"],
        "SNG": ["sng", "song", "sos", "canticles", "cant", "songofsolomon", "songofsongs"],
        "ISA": ["isa", "is", "isaiah"],
        "JER": ["jer", "je", "jr", "jeremiah"],
        "LAM": ["lam", "la", "lamentations"],
        "EZK": ["ezk", "ezek", "eze", "ezekiel"],
        "DAN": ["dan", "da", "dn", "daniel"],
        "HOS": ["hos", "ho", "hosea"],
        "JOL": ["jol", "joel", "jl"],
        "AMO": ["amo", "amos", "am"],
        "OBA": ["oba", "obad", "ob", "obadiah"],
        "JON": ["jon", "jnh", "jonah"],
        "MIC": ["mic", "mi", "micah"],
        "NAM": ["nam", "nah", "na", "nahum"],
        "HAB": ["hab", "hb", "habakkuk"],
        "ZEP": ["zep", "zeph", "zp", "zephaniah"],
        "HAG": ["hag", "hg", "haggai"],
        "ZEC": ["zec", "zech", "zc", "zechariah"],
        "MAL": ["mal", "ml", "malachi"],
        "MAT": ["mat", "matt", "mt", "matthew"],
        "MRK": ["mrk", "mark", "mk", "mr"],
        "LUK": ["luk", "luke", "lk"],
        "JHN": ["jhn", "john", "jn"],
        "ACT": ["act", "acts", "ac"],
        "ROM": ["rom", "ro", "rm", "romans"],
        "1CO": ["1co", "1cor", "1corinthians"],
        "2CO": ["2co", "2cor", "2corinthians"],
        "GAL": ["gal", "ga", "galatians"],
        "EPH": ["eph", "ephes", "ephesians"],
        "PHP": ["php", "phil", "philippians"],
        "COL": ["col", "colossians"],
        "1TH": ["1th", "1thess", "1thes", "1thessalonians"],
        "2TH": ["2th", "2thess", "2thes", "2thessalonians"],
        "1TI": ["1ti", "1tim", "1timothy"],
        "2TI": ["2ti", "2tim", "2timothy"],
        "TIT": ["tit", "titus"],
        "PHM": ["phm", "philem", "phlm", "philemon"],
        "HEB": ["heb", "hebrews"],
        "JAS": ["jas", "jam", "jm", "james"],
        "1PE": ["1pe", "1pet", "1pt", "1peter"],
        "2PE": ["2pe", "2pet", "2pt", "2peter"],
        "1JN": ["1jn", "1jo", "1joh", "1jhn", "1john"],
        "2JN": ["2jn", "2jo", "2joh", "2jhn", "2john"],
        "3JN": ["3jn", "3jo", "3joh", "3jhn", "3john"],
        "JUD": ["jud", "jude", "jd"],
        "REV": ["rev", "re", "rv", "revelation", "revelations"],
    ]
}
