import GenevaCore
import UIKit

/// Where one verse sits in a typeset chapter.
struct VerseSpan {
    let number: Int
    /// The whole verse: number, text and markers (not the separator after it).
    let range: NSRange
    let numberRange: NSRange?
    /// Each word of the verse text, in the same split the voice timings and `Note.wordIndex`
    /// use (single spaces), so a spoken word index maps straight to characters. The typesetter
    /// adds verse numbers and note markers around the words, so these are kept here.
    let words: [NSRange]

    /// The verse without its number and the space after it: the span a highlight, the listening
    /// tint, a selection and the jump flash cover. The number stays off them all, because the
    /// secondary colour on a fill falls under 4.5:1.
    var textRange: NSRange {
        guard let numberRange else { return range }
        let start = min(NSMaxRange(numberRange) + 1, NSMaxRange(range))
        return NSRange(location: start, length: NSMaxRange(range) - start)
    }
}

/// Where one note marker sits in a typeset chapter.
struct MarkerSpan {
    let verse: Int
    let key: String
    /// Index into the verse's notes, in printed order.
    let noteIndex: Int
    let range: NSRange
}

/// An old word the glossary explains, as it sits in a typeset chapter (letters only: the
/// punctuation around it is not part of it).
struct OldWordSpan {
    let verse: Int
    /// The word as printed, without punctuation.
    let printed: String
    let range: NSRange
    let entry: GlossaryEntry
}

/// A chapter as one attributed string plus the tables needed for hit testing and accessibility.
final class TypesetChapter {
    let ref: ChapterRef
    /// "Genesis 1", "Psalm 23": footers and announcements.
    let title: String
    /// Spoken for the heading: "The First Book of Moses, called Genesis. Chapter 1".
    let headingLabel: String
    let text: NSAttributedString
    let headingRange: NSRange
    /// In text order.
    let verses: [VerseSpan]
    let markers: [MarkerSpan]
    let markersByVerse: [Int: [MarkerSpan]]
    /// Verses carrying a personal note (a margin mark beside their first line).
    let personalNotes: Set<Int>
    /// Highlighted verses. The page draws these as bands behind the text; they are not an
    /// attribute of the text, because TextKit fills a background to the whole line height.
    let highlights: [Int: HighlightColor]
    /// Old words marked with a dotted line, in text order; empty when the marks are off.
    let oldWords: [OldWordSpan]
    let oldWordsByVerse: [Int: [OldWordSpan]]
    private let verseIndex: [Int: Int]

    init(ref: ChapterRef, title: String, headingLabel: String, text: NSAttributedString,
         headingRange: NSRange, verses: [VerseSpan], markers: [MarkerSpan], personalNotes: Set<Int>,
         highlights: [Int: HighlightColor] = [:], oldWords: [OldWordSpan] = []) {
        self.ref = ref
        self.title = title
        self.headingLabel = headingLabel
        self.text = text
        self.headingRange = headingRange
        self.verses = verses
        self.markers = markers
        markersByVerse = Dictionary(grouping: markers, by: \.verse)
        self.personalNotes = personalNotes
        self.highlights = highlights
        self.oldWords = oldWords
        oldWordsByVerse = Dictionary(grouping: oldWords, by: \.verse)
        verseIndex = Dictionary(verses.enumerated().map { ($1.number, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Constant time: the read-along asks for the spoken verse several times a second.
    func verse(number: Int) -> VerseSpan? { verseIndex[number].map { verses[$0] } }

    /// The characters of word `word` (0-based) of a verse; nil when out of range.
    func wordRange(verse number: Int, word: Int) -> NSRange? {
        guard let span = verse(number: number), word >= 0, word < span.words.count else { return nil }
        return span.words[word]
    }

    /// The verse whose range holds `index`; a separator between verses belongs to the verse after
    /// it, the heading to the first verse.
    func verse(atCharacter index: Int) -> VerseSpan? {
        guard !verses.isEmpty else { return nil }
        var low = 0, high = verses.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if verses[mid].range.location <= index { low = mid } else { high = mid - 1 }
        }
        let span = verses[low]
        if index >= NSMaxRange(span.range), low + 1 < verses.count { return verses[low + 1] }
        return span
    }

    /// The old word whose letters hold character `index`.
    func oldWord(atCharacter index: Int) -> OldWordSpan? {
        var low = 0, high = oldWords.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = oldWords[mid].range
            if index < range.location { high = mid - 1 } else if index >= NSMaxRange(range) { low = mid + 1 } else { return oldWords[mid] }
        }
        return nil
    }

    /// The verse text inside `clip` as it reads aloud: no verse number, no note markers.
    func spokenText(of span: VerseSpan, clippedTo clip: NSRange) -> String {
        let range = NSIntersectionRange(span.range, clip)
        guard range.length > 0 else { return "" }
        var skip = (markersByVerse[span.number] ?? []).map(\.range)
        if let numberRange = span.numberRange { skip.append(numberRange) }
        skip.sort { $0.location < $1.location }
        let string = text.string as NSString
        var result = ""
        var cursor = range.location
        for gap in skip where NSMaxRange(gap) > cursor && gap.location < NSMaxRange(range) {
            if gap.location > cursor {
                result += string.substring(with: NSRange(location: cursor, length: gap.location - cursor))
            }
            cursor = max(cursor, NSMaxRange(gap))
        }
        if cursor < NSMaxRange(range) {
            result += string.substring(with: NSRange(location: cursor, length: NSMaxRange(range) - cursor))
        }
        return result.replacingOccurrences(of: "\u{202F}", with: "").replacingOccurrences(of: "\u{200A}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Builds a `TypesetChapter` from plain data. No view code, no global state.
enum ChapterTypesetter {
    static func typeset(ref: ChapterRef, book: BookInfo, chapter: Chapter?, title: String,
                        notes: [Int: [Note]], highlights: [Int: HighlightColor], personalNotes: Set<Int> = [],
                        oldWord: ((String, VerseRef) -> GlossaryEntry?)? = nil,
                        style: ReaderStyle) -> TypesetChapter {
        let settings = style.settings
        let em = style.em
        let out = NSMutableAttributedString()

        let body = NSMutableParagraphStyle()
        // Leading is a multiple of the font size (not of the face's own line height, which
        // differs by face), fixed so raised verse numbers never open a line wider.
        let lineHeight = style.lineHeight
        body.minimumLineHeight = lineHeight
        body.maximumLineHeight = lineHeight
        body.alignment = settings.justified ? .justified : .natural
        body.hyphenationFactor = settings.justified ? 1 : 0
        body.lineBreakMode = .byWordWrapping
        // A breath between verse paragraphs; prose runs as one paragraph.
        body.paragraphSpacing = settings.verseLayout == .versePerLine ? (em * 0.2).rounded() : 0

        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: style.bodyFont, .foregroundColor: style.text, .paragraphStyle: body,
        ]
        let raise = (em * 0.34).rounded()
        let numberAttributes: [NSAttributedString.Key: Any] = [
            .font: style.font(scale: 0.62), .foregroundColor: style.secondary,
            .baselineOffset: raise, .paragraphStyle: body,
        ]
        let markerAttributes: [NSAttributedString.Key: Any] = [
            .font: style.italic(style.font(scale: 0.62, weight: .medium)), .foregroundColor: style.accent,
            .baselineOffset: raise, .paragraphStyle: body,
        ]

        // Opening: long name in small caps above chapter 1, then a restrained heading.
        var headingLabel = ""
        // Space above the opening (standard 7). TextKit 1 ignores paragraphSpacingBefore on the
        // first paragraph of the text, so an empty paragraph of fixed height stands in for it.
        let spacer = NSMutableParagraphStyle()
        spacer.minimumLineHeight = (em * 1.1).rounded()
        spacer.maximumLineHeight = spacer.minimumLineHeight
        out.append(NSAttributedString(string: "\n", attributes: [
            .font: style.font(scale: 0.3), .paragraphStyle: spacer,
        ]))
        if ref.chapter == 1 {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineHeightMultiple = 1.2
            paragraph.paragraphSpacing = (em * 0.45).rounded()
            out.append(NSAttributedString(string: book.longName + "\n", attributes: [
                .font: style.smallCaps(style.font(scale: 0.95)), .foregroundColor: style.text,
                .kern: em * 0.05, .paragraphStyle: paragraph,
            ]))
            headingLabel = book.longName + ". "
        }
        let headingText = book.hasChapterName
            ? "\(book.chapterTitleName) \(ref.chapter)"
            : String(localized: "Chapter \(ref.chapter)")
        headingLabel += headingText
        // A title the text itself gives the chapter (a psalm's superscription), where the
        // edition's data has one: set under the heading, and the space below moves under it.
        let chapterTitle = chapter?.title
        let headingParagraph = NSMutableParagraphStyle()
        headingParagraph.alignment = .center
        headingParagraph.lineHeightMultiple = 1.2
        headingParagraph.paragraphSpacing = (em * (chapterTitle == nil ? 1.1 : 0.5)).rounded()
        out.append(NSAttributedString(string: headingText + "\n", attributes: [
            .font: style.font(scale: 1.2), .foregroundColor: style.text,
            .kern: em * 0.02, .paragraphStyle: headingParagraph,
        ]))
        if let chapterTitle {
            let titleParagraph = NSMutableParagraphStyle()
            titleParagraph.alignment = .center
            titleParagraph.lineHeightMultiple = 1.2
            titleParagraph.paragraphSpacing = (em * 1.1).rounded()
            out.append(NSAttributedString(string: chapterTitle + "\n", attributes: [
                .font: style.italic(style.bodyFont), .foregroundColor: style.secondary,
                .paragraphStyle: titleParagraph,
            ]))
            headingLabel += ". " + chapterTitle
        }
        let headingRange = NSRange(location: 0, length: out.length)

        var verses: [VerseSpan] = []
        var markers: [MarkerSpan] = []
        var oldWords: [OldWordSpan] = []
        // A fine dotted line in the secondary colour: quieter than a note marker's gold, and
        // drawn by TextKit with the glyphs, so it follows a word broken across two lines.
        let oldWordAttributes: [NSAttributedString.Key: Any] = [
            .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
            .underlineColor: style.secondary,
        ]
        let separator = settings.verseLayout == .versePerLine ? "\n" : " "

        if chapter == nil {
            // The index lists this chapter but its book file could not be read.
            out.append(NSAttributedString(string: String(localized: "This chapter could not be read. Reinstalling the app restores the text."),
                                          attributes: [.font: style.bodyFont, .foregroundColor: style.secondary,
                                                       .paragraphStyle: body]))
        }

        for (i, verse) in (chapter?.verses ?? []).enumerated() {
            if i > 0 { out.append(NSAttributedString(string: separator, attributes: bodyAttributes)) }
            let start = out.length
            var numberRange: NSRange?
            if settings.showVerseNumbers {
                out.append(NSAttributedString(string: String(verse.n), attributes: numberAttributes))
                numberRange = NSRange(location: start, length: out.length - start)
                // Narrow no-break space: the number never ends a line apart from its verse.
                out.append(NSAttributedString(string: "\u{202F}", attributes: bodyAttributes))
            }
            let text = verse.text(modernLetters: settings.modernLetters)
            let verseNotes = settings.showNoteMarkers ? (notes[verse.n] ?? []) : []
            var words: [NSRange] = []

            if verseNotes.isEmpty {
                let location = out.length
                out.append(NSAttributedString(string: text, attributes: bodyAttributes))
                words = wordRanges(in: text, at: location)
            } else {
                let pieces = text.split(separator: " ", omittingEmptySubsequences: false)
                var before: [Int: [Int]] = [:]
                var atEnd: [Int] = []
                for (k, note) in verseNotes.enumerated() {
                    if let w = note.wordIndex, w >= 0, w < pieces.count {
                        before[w, default: []].append(k)
                    } else {
                        atEnd.append(k)
                    }
                }
                func addMarkers(_ indices: [Int]) {
                    for (j, k) in indices.enumerated() {
                        if j > 0 { out.append(NSAttributedString(string: "\u{200A}", attributes: markerAttributes)) }
                        let location = out.length
                        out.append(NSAttributedString(string: verseNotes[k].key, attributes: markerAttributes))
                        markers.append(MarkerSpan(verse: verse.n, key: verseNotes[k].key, noteIndex: k,
                                                  range: NSRange(location: location, length: out.length - location)))
                    }
                }
                for (wi, word) in pieces.enumerated() {
                    if wi > 0 { out.append(NSAttributedString(string: " ", attributes: bodyAttributes)) }
                    if let indices = before[wi] { addMarkers(indices) }
                    let location = out.length
                    out.append(NSAttributedString(string: String(word), attributes: bodyAttributes))
                    words.append(NSRange(location: location, length: out.length - location))
                }
                addMarkers(atEnd)
            }

            if let oldWord {
                let string = out.string as NSString
                let verseRef = VerseRef(book: ref.book, chapter: ref.chapter, verse: verse.n)
                for word in words {
                    let letters = letterRange(of: word, in: string)
                    guard letters.length > 1 else { continue }
                    let printed = string.substring(with: letters)
                    guard let entry = oldWord(printed, verseRef) else { continue }
                    out.addAttributes(oldWordAttributes, range: letters)
                    oldWords.append(OldWordSpan(verse: verse.n, printed: printed, range: letters, entry: entry))
                }
            }

            let range = NSRange(location: start, length: out.length - start)
            verses.append(VerseSpan(number: verse.n, range: range, numberRange: numberRange, words: words))
        }

        return TypesetChapter(ref: ref, title: title, headingLabel: headingLabel, text: out,
                              headingRange: headingRange, verses: verses, markers: markers,
                              personalNotes: personalNotes, highlights: highlights, oldWords: oldWords)
    }

    /// `word` without the punctuation at either end ("wot," -> "wot"); the glossary's own
    /// normalising strips the same.
    static func letterRange(of word: NSRange, in string: NSString) -> NSRange {
        var start = word.location, end = NSMaxRange(word)
        func isLetter(_ i: Int) -> Bool {
            guard let scalar = UnicodeScalar(string.character(at: i)) else { return true }
            return CharacterSet.letters.contains(scalar)
        }
        while start < end, !isLetter(start) { start += 1 }
        while end > start, !isLetter(end - 1) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    /// UTF-16 ranges of the words of `text` split on single spaces, offset by `location`.
    static func wordRanges(in text: String, at location: Int) -> [NSRange] {
        var ranges: [NSRange] = []
        var start = 0, index = 0
        for unit in text.utf16 {
            if unit == 0x20 {
                ranges.append(NSRange(location: location + start, length: index - start))
                start = index + 1
            }
            index += 1
        }
        ranges.append(NSRange(location: location + start, length: index - start))
        return ranges
    }
}
