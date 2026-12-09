import Foundation

// The glossary of 1599 words: press an old word ("wot", "sith", "bewray") and see its plain
// meaning. English edition only: the file (`glossary.json`, built by tools/build_glossary.py) is
// bundled with the English app and no sibling, and with no file there is no glossary. Format and
// screen design: docs/GLOSSARY.md.

public struct GlossaryEntry: Hashable, Sendable, Identifiable {
    /// The headword: "wot".
    public let word: String
    /// The plain meaning, in the sense the Bible text uses: "know".
    public let meaning: String
    /// Every spelling of it in the text, modern letters and 1599 alike, lower case.
    public let forms: [String]
    /// How many words of the text it applies to (the order of the list).
    public let count: Int
    /// When set, the entry applies only in these verses (a word with an old sense in a few
    /// places: "draught" in Matthew 15:17 is a privy, in Luke 5:4 a haul of fish).
    public let verses: Set<VerseRef>?
    /// A verb whose other old endings may be found by taking one off ("wotteth" finds "wot").
    /// Off for every other entry: in the text "folding" is not a sheepfold nor "whited" a whit.
    public let inflects: Bool
    /// Whether Webster's 1913 dictionary gives this sense.
    public let isConfirmed: Bool
    /// The dictionary headword it was checked under.
    public let dictionaryHeadword: String

    public var id: String { "\(word)|\(meaning)" }

    public init(word: String, meaning: String, forms: [String], count: Int = 0, verses: Set<VerseRef>? = nil,
                inflects: Bool = false, isConfirmed: Bool = true, dictionaryHeadword: String = "") {
        self.word = word
        self.meaning = meaning
        self.forms = forms
        self.count = count
        self.verses = verses
        self.inflects = inflects
        self.isConfirmed = isConfirmed
        self.dictionaryHeadword = dictionaryHeadword
    }

    func applies(in verse: VerseRef?) -> Bool {
        guard let verses else { return true }
        return verse.map(verses.contains) ?? false
    }
}

public struct Glossary: Sendable {
    public static let fileName = "glossary.json"
    public static let currentSchemaVersion = 1

    /// Most frequent first.
    public let entries: [GlossaryEntry]
    private let index: [String: [Int]]

    public init(entries: [GlossaryEntry]) {
        self.entries = entries
        var index: [String: [Int]] = [:]
        for (i, entry) in entries.enumerated() {
            for form in entry.forms { index[Self.normalize(form), default: []].append(i) }
        }
        self.index = index
    }

    /// How a word of the text is looked up: lower case, curly apostrophes made straight, and
    /// anything but letters and apostrophes taken off both ends ("Wot," -> "wot"). The same rule
    /// as tools/build_glossary.py and the Kotlin port.
    public static func normalize(_ word: String) -> String {
        let lowered = word.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        let keep: (Character) -> Bool = { ("a"..."z").contains($0) || $0 == "'" }
        guard let first = lowered.firstIndex(where: keep), let last = lowered.lastIndex(where: keep) else { return "" }
        let core = lowered[first...last]
        let letters: (Character) -> Bool = { ("a"..."z").contains($0) }
        guard let a = core.firstIndex(where: letters), let b = core.lastIndex(where: letters) else { return "" }
        return String(core[a...b])
    }

    /// The meaning of a word as it stands in `verse` (the verse matters only for the few
    /// entries limited to some verses). Its own forms first; then, for a form the list does not
    /// hold, the same word with an old ending taken off ("wotteth", "wottest" -> "wot"), for the
    /// verbs marked `inflects` only.
    /// nil for a word that is not in the glossary.
    public func entry(for word: String, in verse: VerseRef? = nil) -> GlossaryEntry? {
        let key = Self.normalize(word)
        guard !key.isEmpty else { return nil }
        if let found = pick(index[key], verse) { return found }
        for stem in Self.stems(of: key) {
            // Only a verb marked to inflect, and never a sense limited to some verses.
            if let found = pick(index[stem]?.filter { entries[$0].inflects && entries[$0].verses == nil }, verse) {
                return found
            }
        }
        return nil
    }

    private func pick(_ candidates: [Int]?, _ verse: VerseRef?) -> GlossaryEntry? {
        guard let candidates, !candidates.isEmpty else { return nil }
        // A sense limited to this verse wins over the general one.
        if let limited = candidates.first(where: { entries[$0].verses != nil && entries[$0].applies(in: verse) }) {
            return entries[limited]
        }
        return candidates.first { entries[$0].verses == nil }.map { entries[$0] }
    }

    /// Possible bases of an inflected 1599 form, most likely first: "wotteth" -> "wott", "wot",
    /// "wotte". Only endings of at least two letters are taken off, and a base keeps at least
    /// three letters, so short words are not mistaken for others.
    static func stems(of word: String) -> [String] {
        var out: [String] = []
        for ending in ["edst", "eth", "est", "ed", "en", "ing", "es"] where word.hasSuffix(ending) {
            let base = String(word.dropLast(ending.count))
            guard base.count >= 3 else { continue }
            out.append(base)
            if let last = base.last, base.count >= 4, base.dropLast().last == last {
                out.append(String(base.dropLast()))     // wott -> wot
            }
            out.append(base + "e")                      // contemn-eth -> contemne
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: Loading

    /// Reads `glossary.json` from a directory (the app bundle). nil when there is none (every
    /// sibling edition) or it cannot be read: then the app has no glossary and nothing changes.
    public static func load(from directory: URL) -> Glossary? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return decode(data)
    }

    public static func decode(_ data: Data) -> Glossary? {
        struct File: Decodable {
            struct Source: Decodable {
                let headword: String?
                let confirmed: Bool?
            }
            struct Entry: Decodable {
                let word: String
                let meaning: String
                let forms: [String]
                let count: Int?
                let verses: [String]?
                let inflects: Bool?
                let source: Source?
            }
            let schemaVersion: Int
            let entries: [Entry]
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data),
              file.schemaVersion <= currentSchemaVersion else { return nil }
        let entries = file.entries.compactMap { e -> GlossaryEntry? in
            var verses: Set<VerseRef>?
            if let refs = e.verses {
                let parsed = refs.compactMap(Self.verseRef)
                // A limit this version cannot read would make the entry show everywhere: leave it out.
                guard parsed.count == refs.count, !parsed.isEmpty else { return nil }
                verses = Set(parsed)
            }
            return GlossaryEntry(word: e.word, meaning: e.meaning, forms: e.forms, count: e.count ?? 0,
                                 verses: verses, inflects: e.inflects ?? false,
                                 isConfirmed: e.source?.confirmed ?? false,
                                 dictionaryHeadword: e.source?.headword ?? "")
        }
        return Glossary(entries: entries)
    }

    /// "GEN 45:6" -> GEN 45:6.
    static func verseRef(_ text: String) -> VerseRef? {
        let parts = text.split(separator: " ")
        guard parts.count == 2 else { return nil }
        let place = parts[1].split(separator: ":")
        guard place.count == 2, let c = Int(place[0]), let v = Int(place[1]) else { return nil }
        return VerseRef(book: String(parts[0]), chapter: c, verse: v)
    }
}
