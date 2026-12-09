import UIKit

/// One typeset chapter laid out into pages of a fixed size with TextKit 1: one text storage,
/// one layout manager, one text container per page. A line that does not fit goes whole to the
/// next container, so a page never cuts a line.
final class PaginatedChapter {
    let typeset: TypesetChapter
    let pageSize: CGSize
    let storage: NSTextStorage
    let layoutManager: NSLayoutManager
    private(set) var containers: [NSTextContainer] = []
    private(set) var glyphRanges: [NSRange] = []
    private(set) var characterRanges: [NSRange] = []

    var pageCount: Int { containers.count }

    init(typeset: TypesetChapter, pageSize: CGSize) {
        self.typeset = typeset
        self.pageSize = pageSize
        storage = NSTextStorage(attributedString: typeset.text)
        layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = false
        layoutManager.usesFontLeading = true
        storage.addLayoutManager(layoutManager)

        let totalGlyphs = layoutManager.numberOfGlyphs
        // Bound the loop: a line taller than the page would otherwise never be placed.
        while containers.count < 5000 {
            let container = NSTextContainer(size: pageSize)
            container.lineFragmentPadding = 0
            layoutManager.addTextContainer(container)
            let glyphs = layoutManager.glyphRange(for: container)
            if glyphs.length == 0, !containers.isEmpty {
                layoutManager.removeTextContainer(at: layoutManager.textContainers.count - 1)
                break
            }
            containers.append(container)
            glyphRanges.append(glyphs)
            characterRanges.append(layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            if NSMaxRange(glyphs) >= totalGlyphs { break }
        }
    }

    func clampedPage(_ index: Int) -> Int { min(max(index, 0), pageCount - 1) }

    func pageContains(character index: Int, page: Int) -> Bool {
        page >= 0 && page < pageCount && NSLocationInRange(index, characterRanges[page])
    }

    /// The page holding the character at `index`.
    func pageIndex(forCharacter index: Int) -> Int {
        var low = 0, high = pageCount - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if characterRanges[mid].location <= index { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The page for a verse: at `fraction` (0...1) of the way through it. The first verse at
    /// fraction 0 is the first page, so the chapter heading shows with it.
    func pageIndex(forVerse number: Int, fraction: Double = 0) -> Int {
        guard let span = typeset.verse(number: number) ?? typeset.verses.last(where: { $0.number < number })
                ?? typeset.verses.first else { return 0 }
        if fraction <= 0, span.number == typeset.verses.first?.number { return 0 }
        // Rounded to nearest so that topVerse(ofPage:) maps back to exactly the same page.
        let offset = Int((Double(span.range.length) * min(max(fraction, 0), 1)).rounded())
        return pageIndex(forCharacter: span.range.location + min(offset, max(span.range.length - 1, 0)))
    }

    /// The verse at the top of a page, and how far into it the page starts (0...1).
    func topVerse(ofPage page: Int) -> (number: Int, fraction: Double)? {
        let first = characterRanges[clampedPage(page)].location
        guard let span = typeset.verse(atCharacter: first) else { return nil }
        guard first > span.range.location, span.range.length > 0 else { return (span.number, 0) }
        return (span.number, Double(first - span.range.location) / Double(span.range.length))
    }

    /// Where listening should start for this page: the top verse, with the index of its first
    /// word that begins on the page when the verse began on the page before (nil: from the
    /// verse's start). A page holding only the tail of a word moves on to the next verse.
    func firstWord(onPage page: Int) -> (number: Int, word: Int?)? {
        let first = characterRanges[clampedPage(page)].location
        guard let span = typeset.verse(atCharacter: first) else { return nil }
        guard first > span.range.location else { return (span.number, nil) }
        if let word = span.words.firstIndex(where: { $0.location >= first }) { return (span.number, word) }
        if let next = typeset.verses.first(where: { $0.range.location > span.range.location }) {
            return (next.number, nil)
        }
        return (span.number, nil)
    }

    /// Verses that have at least one character on the page, in order.
    func verses(onPage page: Int) -> [VerseSpan] {
        let range = characterRanges[clampedPage(page)]
        return typeset.verses.filter { NSIntersectionRange($0.range, range).length > 0 }
    }

    // MARK: Geometry within a page (container coordinates)

    /// Line-by-line rectangles for the characters of `range` that fall on `page`.
    func rects(for range: NSRange, onPage page: Int) -> [CGRect] {
        let clipped = NSIntersectionRange(range, characterRanges[page])
        guard clipped.length > 0 else { return [] }
        let glyphs = layoutManager.glyphRange(forCharacterRange: clipped, actualCharacterRange: nil)
        var rects: [CGRect] = []
        layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs,
                                              withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                              in: containers[page]) { rect, _ in rects.append(rect) }
        return rects
    }

    /// One line's share of a run of characters.
    struct LinePiece {
        /// From the first to the last character on the line (spaces at either end left out),
        /// at the full height of the line fragment.
        let rect: CGRect
        /// The baseline of the line's body text (container y).
        let baseline: CGFloat
    }

    /// The characters of `range` that fall on `page`, line by line, each with its baseline.
    /// A space the line was wrapped at is left off, so every line ends at its last letter.
    func linePieces(for range: NSRange, onPage page: Int) -> [LinePiece] {
        let clipped = NSIntersectionRange(range, characterRanges[page])
        guard clipped.length > 0 else { return [] }
        let glyphs = layoutManager.glyphRange(forCharacterRange: clipped, actualCharacterRange: nil)
        var lines: [NSRange] = []
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, lineGlyphs, _ in
            lines.append(lineGlyphs)
        }
        let string = storage.string as NSString
        let container = containers[page]
        let nothingSelected = NSRange(location: NSNotFound, length: 0)
        var pieces: [LinePiece] = []
        for lineGlyphs in lines {
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard part.length > 0 else { continue }
            var characters = NSIntersectionRange(
                layoutManager.characterRange(forGlyphRange: part, actualGlyphRange: nil), clipped)
            while characters.length > 0, Self.isSpace(string.character(at: NSMaxRange(characters) - 1)) {
                characters.length -= 1
            }
            while characters.length > 0, Self.isSpace(string.character(at: characters.location)) {
                characters.location += 1
                characters.length -= 1
            }
            guard characters.length > 0 else { continue }
            let trimmed = layoutManager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
            var rect = CGRect.null
            layoutManager.enumerateEnclosingRects(forGlyphRange: trimmed, withinSelectedGlyphRange: nothingSelected,
                                                  in: container) { piece, _ in rect = rect.union(piece) }
            guard !rect.isNull, rect.width > 0 else { continue }
            pieces.append(LinePiece(rect: rect, baseline: bodyBaseline(in: characters)))
        }
        return pieces
    }

    /// The bands behind the characters of `range` on `page`, one per line: trimmed from the full
    /// line height (which includes the leading) to `band`, placed from each line's baseline.
    /// Every band has the same height and lines sit a whole number of points apart, so the bands
    /// of a verse are evenly spaced and never touch. The top is rounded to a whole point.
    func bandRects(for range: NSRange, onPage page: Int, band: TextBand) -> [CGRect] {
        linePieces(for: range, onPage: page).map { piece in
            CGRect(x: piece.rect.minX - band.sidePadding, y: (piece.baseline - band.aboveBaseline).rounded(),
                   width: piece.rect.width + 2 * band.sidePadding, height: band.height)
        }
    }

    /// The baseline (container y) of the line holding `characters`, read from the first of them
    /// that is not raised (verse numbers and note markers carry a baseline offset).
    private func bodyBaseline(in characters: NSRange) -> CGFloat {
        var index = characters.location
        let end = NSMaxRange(characters)
        while index < end {
            var run = NSRange(location: index, length: 1)
            let raise = storage.attribute(.baselineOffset, at: index, effectiveRange: &run) as? NSNumber
            if (raise?.doubleValue ?? 0) == 0 { break }
            index = max(NSMaxRange(run), index + 1)
        }
        let glyph = layoutManager.glyphIndexForCharacter(at: index < end ? index : characters.location)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return line.minY + layoutManager.location(forGlyphAt: glyph).y
    }

    /// Spaces of every kind the typesetter uses, and line ends.
    private static func isSpace(_ unit: unichar) -> Bool {
        switch unit {
        case 0x20, 0x09, 0x0A, 0x0D, 0xA0, 0x200A, 0x202F, 0x2028, 0x2029: true
        default: false
        }
    }

    /// The baseline (container y) of the line holding the character at `index`, if it is on `page`.
    func baseline(ofCharacter index: Int, onPage page: Int) -> CGFloat? {
        guard NSLocationInRange(index, characterRanges[page]) else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return line.minY + layoutManager.location(forGlyphAt: glyph).y
    }

    /// The character under `point`, or nil when the point is off the text of the page.
    func characterIndex(at point: CGPoint, onPage page: Int) -> Int? {
        let glyphs = glyphRanges[page]
        guard glyphs.length > 0 else { return nil }
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: point, in: containers[page], fractionOfDistanceThroughGlyph: &fraction)
        guard NSLocationInRange(glyph, glyphs) else { return nil }
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard point.y >= line.minY - 4, point.y <= line.maxY + 4 else { return nil }
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        guard point.x <= used.maxX + 24 else { return nil }
        return layoutManager.characterIndexForGlyph(at: glyph)
    }

    /// The note marker nearest `point` within a generous hit area.
    func marker(near point: CGPoint, onPage page: Int) -> MarkerSpan? {
        let pageRange = characterRanges[page]
        var best: (MarkerSpan, CGFloat)?
        for marker in typeset.markers where NSIntersectionRange(marker.range, pageRange).length > 0 {
            for rect in rects(for: marker.range, onPage: page) {
                // Markers are tiny; give them about a 44 pt target.
                let target = rect.insetBy(dx: -max(0, (44 - rect.width) / 2), dy: -max(0, (44 - rect.height) / 2))
                guard target.contains(point) else { continue }
                let distance = hypot(point.x - rect.midX, point.y - rect.midY)
                if best == nil || distance < best!.1 { best = (marker, distance) }
            }
        }
        return best?.0
    }
}
