import Foundation

/// One verse that matched a search.
public struct SearchHit: Sendable, Identifiable, Hashable {
    public let ref: VerseRef
    /// The verse text in the spelling that was asked for (modern letters or 1599).
    public let text: String
    /// Every match in `text`, in order. Never empty.
    public let ranges: [Range<String.Index>]

    public var id: VerseRef { ref }
    public var range: Range<String.Index> { ranges[0] }
}

public struct SearchResults: Sendable {
    public let query: String
    /// Matching verses in canonical order, at most the limit asked for.
    public let hits: [SearchHit]
    /// Number of matching verses in the whole Bible (may exceed `hits.count`).
    public let totalCount: Int

    public var isTruncated: Bool { totalCount > hits.count }

    public static func empty(_ query: String) -> SearchResults {
        SearchResults(query: query, hits: [], totalCount: 0)
    }
}

/// Full-text search over every book. Runs off the main actor; the first search loads every
/// book and builds a folded copy of the text, later searches reuse it.
///
/// Matching is case-insensitive and folds the old letters (v to u, j to i) on both sides, so
/// "love" finds "loue" and "loue" finds itself. The query matches as one phrase of whole words
/// ("love" does not match "loued"); a trailing "*" matches any word ending ("lou*").
///
/// An edition whose index says `"searchFold": "accents"` is folded the other way: accents are
/// ignored and u/v, i/j are left alone, so "jehova" finds "Jehová" (`SearchFold.accents`).
public actor BibleSearch {
    public let store: BibleStore
    private let mode: SearchFold
    private var corpus: [Entry]?

    private struct Entry {
        let ref: VerseRef
        let verse: Verse
        let folded: [UInt8]
    }

    public init(store: BibleStore) {
        self.store = store
        self.mode = store.searchFold
    }

    /// Loads and folds all text now (optional; the first search does it anyway).
    public func prepare() async throws {
        _ = try await loadCorpus()
    }

    public func search(_ query: String, modernLetters: Bool = true, limit: Int = 500) async throws -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var q = trimmed.lowercased()
            .replacing(#/\s+/#, with: " ")
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(["*"]))
        let prefixMatch = q.hasSuffix("*")
        if prefixMatch { q.removeLast() }
        let needle = mode == .accents
            ? Self.trimmed(Self.foldAccents(q).bytes)
            : Self.fold(q.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return .empty(trimmed) }

        let entries = try await loadCorpus()
        var hits: [SearchHit] = []
        var total = 0
        for (i, entry) in entries.enumerated() {
            if i % 2048 == 0 { try Task.checkCancellation() }
            let offsets = Self.matches(of: needle, in: entry.folded, wholeWordEnd: !prefixMatch)
            guard !offsets.isEmpty else { continue }
            total += 1
            guard hits.count < limit else { continue }
            let text = entry.verse.text(modernLetters: modernLetters)
            let ranges = mode == .accents
                ? Self.accentRanges(needle: needle, in: text, wholeWordEnd: !prefixMatch)
                : Self.ranges(offsets, length: needle.count, needle: needle, in: text)
            if !ranges.isEmpty { hits.append(SearchHit(ref: entry.ref, text: text, ranges: ranges)) }
        }
        return SearchResults(query: trimmed, hits: hits, totalCount: total)
    }

    private func loadCorpus() async throws -> [Entry] {
        if let corpus { return corpus }
        var entries: [Entry] = []
        entries.reserveCapacity(31_200)
        for book in store.books {
            try Task.checkCancellation()
            let text = try store.text(of: book.id)
            for chapter in text.chapters {
                for verse in chapter.verses {
                    entries.append(Entry(
                        ref: VerseRef(book: book.id, chapter: chapter.n, verse: verse.n),
                        verse: verse,
                        folded: mode == .accents ? Self.foldAccents(verse.original).bytes : Self.fold(verse.original)))
                }
            }
        }
        // Another caller may have finished first while this one was loading.
        if let corpus { return corpus }
        corpus = entries
        return entries
    }

    // MARK: Matching on UTF-8 bytes

    /// ASCII-only folding keeps the byte length, so byte offsets map straight back to the
    /// original and the modern text (their letter swaps are ASCII for ASCII too).
    static func fold(_ s: String) -> [UInt8] {
        s.utf8.map { b in
            var c = b
            if c >= 65 && c <= 90 { c += 32 }
            if c == 118 { c = 117 }  // v -> u
            if c == 106 { c = 105 }  // j -> i
            return c
        }
    }

    /// Folding for `SearchFold.accents`: lower case, accents and other marks dropped, and
    /// everything that is not a letter or digit turned into one space (so "¿Con" starts a word
    /// and a phrase matches across a comma). `origin[i]` is the offset, in unicode scalars of
    /// `s`, of the letter that folded byte `i` came from; the byte length is not kept, which
    /// is why matches are mapped back through it.
    static func foldAccents(_ s: String) -> (bytes: [UInt8], origin: [Int]) {
        var bytes: [UInt8] = []
        var origin: [Int] = []
        bytes.reserveCapacity(s.utf8.count)
        origin.reserveCapacity(s.utf8.count)
        func space(_ at: Int) {
            if bytes.last != 32 {
                bytes.append(32)
                origin.append(at)
            }
        }
        for (at, scalar) in s.unicodeScalars.enumerated() {
            let v = scalar.value
            if v < 128 {
                let b = UInt8(v)
                if b >= 65 && b <= 90 {
                    bytes.append(b + 32)
                    origin.append(at)
                } else if (b >= 97 && b <= 122) || (b >= 48 && b <= 57) {
                    bytes.append(b)
                    origin.append(at)
                } else {
                    space(at)
                }
                continue
            }
            if scalar.properties.generalCategory == .nonspacingMark { continue }
            guard scalar.properties.isAlphabetic || scalar.properties.numericType != nil else {
                space(at)
                continue
            }
            // A letter with a mark: its base letter. A letter with none (ß, œ) stays itself.
            let folded = String(scalar).lowercased()
                .folding(options: .diacriticInsensitive, locale: nil)
            for b in folded.utf8 {
                bytes.append(b)
                origin.append(at)
            }
        }
        return (bytes, origin)
    }

    private static func trimmed(_ bytes: [UInt8]) -> [UInt8] {
        var b = bytes[...]
        while b.first == 32 { b = b.dropFirst() }
        while b.last == 32 { b = b.dropLast() }
        return Array(b)
    }

    /// Where the needle sits in the text as shown, for `SearchFold.accents`.
    private static func accentRanges(needle: [UInt8], in text: String, wholeWordEnd: Bool) -> [Range<String.Index>] {
        let folded = foldAccents(text)
        let scalars = text.unicodeScalars
        return matches(of: needle, in: folded.bytes, wholeWordEnd: wholeWordEnd).compactMap { off in
            let first = folded.origin[off], last = folded.origin[off + needle.count - 1]
            let start = scalars.index(scalars.startIndex, offsetBy: first)
            var end = scalars.index(scalars.startIndex, offsetBy: last + 1)
            // Take in any marks that follow the last letter (text in decomposed form).
            while end < scalars.endIndex, scalars[end].properties.generalCategory == .nonspacingMark {
                end = scalars.index(after: end)
            }
            guard let s = start.samePosition(in: text), let e = end.samePosition(in: text) else { return nil }
            return s..<e
        }
    }

    private static func isWordByte(_ b: UInt8) -> Bool {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b >= 128
    }

    static func matches(of needle: [UInt8], in hay: [UInt8], wholeWordEnd: Bool) -> [Int] {
        let n = needle.count, h = hay.count
        guard n > 0, n <= h else { return [] }
        let first = needle[0]
        var result: [Int] = []
        var i = 0
        while i <= h - n {
            if hay[i] == first, i == 0 || !isWordByte(hay[i - 1]) {
                var j = 1
                while j < n && hay[i + j] == needle[j] { j += 1 }
                if j == n, !wholeWordEnd || i + n == h || !isWordByte(hay[i + n]) {
                    result.append(i)
                    i += n
                    continue
                }
            }
            i += 1
        }
        return result
    }

    private static func ranges(_ offsets: [Int], length: Int, needle: [UInt8], in text: String) -> [Range<String.Index>] {
        let utf8 = text.utf8
        // The display text should fold to the same bytes; if it ever does not, search it directly.
        let folded = fold(text)
        let valid = offsets.allSatisfy { $0 + length <= folded.count && Array(folded[$0..<$0 + length]) == needle }
        let use = valid ? offsets : matches(of: needle, in: folded, wholeWordEnd: false)
        return use.compactMap { off in
            let start = utf8.index(utf8.startIndex, offsetBy: off)
            let end = utf8.index(start, offsetBy: length)
            guard let s = start.samePosition(in: text), let e = end.samePosition(in: text) else { return nil }
            return s..<e
        }
    }
}
