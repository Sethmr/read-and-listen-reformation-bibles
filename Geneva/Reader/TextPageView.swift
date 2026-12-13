import GenevaCore
import UIKit

/// What a page asks of the controller that owns the stream.
protocol ReaderPageActions: AnyObject {
    /// VoiceOver page turn. Returns false at either end of the stream.
    func pageRequestsTurn(forward: Bool) -> Bool
    func pageRequestsNotes(for marker: MarkerSpan, in chapter: ChapterRef)
    func pageRequestsSelection(_ verse: VerseRef)
    /// The person's own note on a verse (the margin mark).
    func pageRequestsMyNote(_ verse: VerseRef)
    /// What is saved for a verse, as VoiceOver reads it after the verse ("Bookmarked,
    /// highlighted yellow, has my note"); nil when nothing is saved. Asked each time VoiceOver
    /// reads the verse, so it is never out of date.
    func pageSavedSummary(for verse: VerseRef) -> String?
    /// Whether the controls are showing (names the "Show controls" / "Hide controls" action).
    var pageControlsVisible: Bool { get }
    /// Shows the controls if they are hidden, hides them if they show.
    func pageRequestsControlsToggle()
    /// VoiceOver's actions on a verse that the host carries out: listen from here, bookmark,
    /// highlight, my note, copy, share. `source` and `rect` (in the source's coordinates) are
    /// where a share sheet points.
    func pageVerseActions(for verse: VerseRef, source: UIView, rect: CGRect) -> [UIAccessibilityCustomAction]
}

/// One page of text, drawn straight from the chapter's layout manager. Its bounds are exactly
/// the page's text container.
///
/// Drawn in layers so everything that marks a verse sits behind the glyphs: the highlight
/// bands (only when the page has any), then the read-along marks, then the selection and
/// jump tints, then the glyphs on a transparent layer. Moving a mark is then a layer frame
/// change, never a redraw of the text. Every one of them is a band trimmed to the text
/// (`TextBand`), never the whole line height, and none covers a verse number.
final class TextPageView: UIView {
    /// The side of the page that faces away from the spine: where personal-note marks go.
    enum OuterEdge { case left, right }

    let chapter: PaginatedChapter
    let pageIndex: Int
    let style: ReaderStyle
    let outerEdge: OuterEdge
    /// The room beside the outer edge of the page, down to the safe area (16 pt on a narrow
    /// window): a personal-note mark has to fit inside it.
    let outerMargin: CGFloat
    weak var actions: ReaderPageActions?

    private var selectionViews: [UIView] = []
    private var cachedElements: [UIAccessibilityElement]?
    private let markView = UIView()
    private let glyphView: PageGlyphView
    private var verseLayers: [CALayer] = []
    private var wordLayers: [CALayer] = []
    private var shownVerse: Int?
    private var shownWord: NSRange?
    private lazy var readAlongColors = ReadAlongColors(style: style)
    /// Personal-note marks in this view's coordinates (they sit outside its bounds, in the margin).
    private(set) var noteMarks: [(verse: Int, frame: CGRect)] = []

    var chapterRef: ChapterRef { chapter.typeset.ref }
    var characterRange: NSRange { chapter.characterRanges[pageIndex] }

    init(chapter: PaginatedChapter, pageIndex: Int, style: ReaderStyle, outerEdge: OuterEdge = .right,
         outerMargin: CGFloat = 24) {
        let page = chapter.clampedPage(pageIndex)
        self.chapter = chapter
        self.pageIndex = page
        self.style = style
        self.outerEdge = outerEdge
        self.outerMargin = outerMargin
        glyphView = PageGlyphView(chapter: chapter, pageIndex: page)
        super.init(frame: CGRect(origin: .zero, size: chapter.pageSize))
        backgroundColor = style.background
        isOpaque = true
        isAccessibilityElement = false

        let highlights = highlightBands()
        if !highlights.isEmpty {
            addSubview(HighlightBandsView(bands: highlights, pageSize: chapter.pageSize, metrics: style.band))
        }
        markView.frame = bounds
        markView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        markView.isUserInteractionEnabled = false
        markView.isAccessibilityElement = false
        addSubview(markView)
        addSubview(glyphView)
        addNoteMarks()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The highlight bands on this page: one for each line of each highlighted verse, over the
    /// verse's text only. Empty when nothing on the page is highlighted (no layer is made then).
    private func highlightBands() -> [HighlightBandsView.Band] {
        let typeset = chapter.typeset
        guard !typeset.highlights.isEmpty else { return [] }
        var bands: [HighlightBandsView.Band] = []
        for span in chapter.verses(onPage: pageIndex) {
            guard let colour = typeset.highlights[span.number] else { continue }
            let fill = style.palette.highlight(colour).uiColor
            let bar = colour.markColor(isDark: style.isDark)
            for rect in chapter.bandRects(for: span.textRange, onPage: pageIndex, band: style.band) {
                bands.append(.init(rect: rect, fill: fill, bar: bar))
            }
        }
        return bands
    }

    // MARK: Read-along

    /// Whether `state` concerns this page's chapter (cheap; the marks object asks before applying).
    func isAffected(by state: ReadAlongState?) -> Bool {
        state?.verse.chapterRef == chapterRef || shownVerse != nil
    }

    /// Tints the spoken verse and marks the spoken word, if they are on this page; clears
    /// them otherwise. Only the layers that changed move.
    func applyReadAlong(_ state: ReadAlongState?) {
        var verse: VerseSpan?
        var word: NSRange?
        if let state, state.verse.chapterRef == chapterRef,
           let span = chapter.typeset.verse(number: state.verse.verse),
           NSIntersectionRange(span.range, characterRange).length > 0 {
            verse = span
            if let w = state.word, w >= 0, w < span.words.count { word = span.words[w] }
        }
        guard verse?.number != shownVerse || word != shownWord else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if verse?.number != shownVerse {
            shownVerse = verse?.number
            // Verse numbers stay off the tint, as with highlights (secondary on a tint dips under
            // 4.5:1). The same bands as a highlight, so a tint over a highlight sits exactly on it.
            let rects = verse.map { chapter.bandRects(for: $0.textRange, onPage: pageIndex, band: style.band) } ?? []
            place(&verseLayers, rects: rects, color: readAlongColors.verseTint, cornerRadius: style.band.cornerRadius,
                  outline: nil)
        }
        if word != shownWord {
            shownWord = word
            // The word's own stretch of the same band.
            let rects = word.map { chapter.bandRects(for: $0, onPage: pageIndex, band: style.band) } ?? []
            place(&wordLayers, rects: rects, color: readAlongColors.word, cornerRadius: style.band.cornerRadius,
                  outline: readAlongColors.wordOutline)
        }
        CATransaction.commit()
    }

    /// Reuses layers: a word normally moves one layer.
    private func place(_ layers: inout [CALayer], rects: [CGRect], color: CGColor, cornerRadius: CGFloat,
                       outline: CGColor?) {
        while layers.count < rects.count {
            let layer = CALayer()
            layer.backgroundColor = color
            layer.cornerRadius = cornerRadius
            if let outline {
                layer.borderColor = outline
                layer.borderWidth = 1.5
            }
            markView.layer.addSublayer(layer)
            layers.append(layer)
        }
        for (i, layer) in layers.enumerated() {
            if i < rects.count {
                layer.frame = rects[i]
                layer.isHidden = false
            } else {
                layer.isHidden = true
            }
        }
    }

    // MARK: Personal-note marks

    /// A small quiet mark in the outer margin beside the first line of each verse carrying a
    /// personal note (the line where the verse starts; a verse continued from the page before
    /// has its mark there).
    private func addNoteMarks() {
        let typeset = chapter.typeset
        guard !typeset.personalNotes.isEmpty else { return }
        // Mark and gap stay inside the outer margin with a little to spare, so the mark is never
        // cut by the window edge: 6 pt and up to 12 pt in a margin of 24 pt or more, 4 pt and up
        // to 10 pt in the 16 pt margin of a narrow window.
        let gap: CGFloat = outerMargin < 22 ? 4 : 6
        let size = max(6, min(12, max(8, (style.em * 0.55).rounded()), (outerMargin - gap - 2).rounded(.down)))
        let image = UIImage(systemName: "note.text",
                            withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .regular))
        for number in typeset.personalNotes.sorted() {
            guard let span = typeset.verse(number: number), NSLocationInRange(span.range.location, characterRange),
                  let baseline = chapter.baseline(ofCharacter: span.words.first?.location ?? span.range.location,
                                                  onPage: pageIndex) else { continue }
            let centreY = baseline - style.bodyFont.xHeight / 2
            let x = outerEdge == .left ? -gap - size : bounds.width + gap
            let frame = CGRect(x: x, y: (centreY - size / 2).rounded(), width: size, height: size)
            let mark = UIImageView(image: image)
            mark.tintColor = style.secondary
            mark.contentMode = .center
            mark.frame = frame
            mark.isAccessibilityElement = false
            mark.isUserInteractionEnabled = false
            addSubview(mark)
            noteMarks.append((number, frame))
        }
    }

    /// The verse whose personal-note mark is under `point`, with about a 44 pt target that
    /// stays in the margin so it never takes a tap meant for the text.
    func personalNote(near point: CGPoint) -> VerseRef? {
        for mark in noteMarks {
            var target = mark.frame.insetBy(dx: -max(0, (44 - mark.frame.width) / 2), dy: -max(0, (44 - mark.frame.height) / 2))
            if outerEdge == .left {
                target.size.width = min(target.width, max(0, -target.minX))
            } else {
                let cut = max(0, bounds.width - target.minX)
                target.origin.x += cut
                target.size.width = max(0, target.width - cut)
            }
            if target.contains(point) {
                return VerseRef(book: chapterRef.book, chapter: chapterRef.chapter, verse: mark.verse)
            }
        }
        return nil
    }

    // MARK: Hit testing (point in this view's coordinates)

    func verse(at point: CGPoint) -> VerseRef? {
        // The book name and chapter heading are not a verse.
        guard let index = chapter.characterIndex(at: point, onPage: pageIndex),
              !NSLocationInRange(index, chapter.typeset.headingRange),
              let span = chapter.typeset.verse(atCharacter: index) else { return nil }
        return VerseRef(book: chapterRef.book, chapter: chapterRef.chapter, verse: span.number)
    }

    func marker(near point: CGPoint) -> MarkerSpan? {
        chapter.marker(near: point, onPage: pageIndex)
    }

    /// The marked old word under `point`, with the rectangle of its letters on this page (the
    /// first line's, for a word broken across two). The target is the word's own box, grown to
    /// the full line and a few points either side, so a tap between words is not taken.
    func oldWord(at point: CGPoint) -> (OldWordSpan, CGRect)? {
        guard !chapter.typeset.oldWords.isEmpty,
              let index = chapter.characterIndex(at: point, onPage: pageIndex) else { return nil }
        let typeset = chapter.typeset
        // The glyph nearest the point may be the space or punctuation beside the word.
        let candidates = [index, index - 1, index + 1].compactMap { typeset.oldWord(atCharacter: $0) }
        for word in candidates {
            let rects = chapter.rects(for: word.range, onPage: pageIndex)
            let lineHeight = style.lineHeight
            for rect in rects {
                let target = rect.insetBy(dx: -6, dy: -max(0, (lineHeight - rect.height) / 2))
                if target.contains(point) { return (word, rects[0]) }
            }
        }
        return nil
    }

    func contains(verse: VerseRef) -> Bool {
        guard verse.chapterRef == chapterRef, let span = chapter.typeset.verse(number: verse.verse) else { return false }
        return NSIntersectionRange(span.range, characterRange).length > 0
    }

    // MARK: Tints

    /// Shows the long-pressed verse in the accent colour while its menu is up.
    func setSelection(_ verse: VerseRef?) {
        selectionViews.forEach { $0.removeFromSuperview() }
        selectionViews = []
        guard let verse, contains(verse: verse) else { return }
        selectionViews = addTint(for: verse, alpha: AccentTint.selection)
    }

    /// Briefly tints a verse so the eye finds it after a jump. Without motion, the tint simply
    /// appears and goes.
    func flash(_ verse: VerseRef, animated: Bool) {
        guard contains(verse: verse) else { return }
        let views = addTint(for: verse, alpha: AccentTint.jump(isDark: style.isDark))
        if animated {
            UIView.animate(withDuration: 1.2, delay: 0.6, options: [.curveEaseOut, .allowUserInteraction],
                           animations: { views.forEach { $0.alpha = 0 } },
                           completion: { _ in views.forEach { $0.removeFromSuperview() } })
        } else {
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                views.forEach { $0.removeFromSuperview() }
            }
        }
    }

    /// Bands over the verse's text (not its number), behind the glyphs so the letters keep
    /// their full colour.
    private func addTint(for verse: VerseRef, alpha: CGFloat) -> [UIView] {
        guard let span = chapter.typeset.verse(number: verse.verse) else { return [] }
        return chapter.bandRects(for: span.textRange, onPage: pageIndex, band: style.band).map { rect in
            let tint = UIView(frame: rect)
            tint.backgroundColor = style.accent.withAlphaComponent(alpha)
            tint.layer.cornerRadius = style.band.cornerRadius
            tint.isUserInteractionEnabled = false
            tint.isAccessibilityElement = false
            insertSubview(tint, belowSubview: glyphView)
            return tint
        }
    }

    // MARK: Accessibility

    override var accessibilityElements: [Any]? {
        get {
            if cachedElements == nil { cachedElements = makeAccessibilityElements() }
            return cachedElements
        }
        set { cachedElements = newValue as? [UIAccessibilityElement] }
    }

    private func makeAccessibilityElements() -> [UIAccessibilityElement] {
        var elements: [UIAccessibilityElement] = []
        let typeset = chapter.typeset
        let pageRange = characterRange

        if NSIntersectionRange(typeset.headingRange, pageRange).length > 0 {
            let heading = UIAccessibilityElement(accessibilityContainer: self)
            heading.accessibilityLabel = typeset.headingLabel
            heading.accessibilityTraits = .header
            heading.accessibilityFrameInContainerSpace = union(chapter.rects(for: typeset.headingRange, onPage: pageIndex))
            elements.append(heading)
        }

        for span in chapter.verses(onPage: pageIndex) {
            let text = typeset.spokenText(of: span, clippedTo: pageRange)
            let continued = span.range.location < pageRange.location
            let ref = VerseRef(book: chapterRef.book, chapter: chapterRef.chapter, verse: span.number)
            let element = VerseAccessibilityElement(accessibilityContainer: self)
            element.ref = ref
            element.onActivate = { [weak self] in self?.actions?.pageRequestsSelection(ref) }
            element.accessibilityLabel = continued
                ? String(localized: "Verse \(span.number), continued. \(text)")
                : String(localized: "Verse \(span.number). \(text)")
            element.accessibilityTraits = .staticText
            element.accessibilityFrameInContainerSpace = union(chapter.rects(for: span.range, onPage: pageIndex))
            element.accessibilityHint = String(localized: "Double-tap for verse options.")
            // Bookmarks change without the page being rebuilt, so the saved state and the name
            // of the controls action are read when VoiceOver asks, not fixed here.
            element.savedSummary = { [weak self] in self?.actions?.pageSavedSummary(for: ref) }
            let markers = typeset.markersByVerse[span.number] ?? []
            // The old words of the verse that are on this page.
            let oldWords = (typeset.oldWordsByVerse[span.number] ?? []).filter { NSLocationInRange($0.range.location, pageRange) }
            element.customActions = { [weak self, weak element] in
                guard let self else { return [] }
                return customActions(for: ref, frame: element?.accessibilityFrameInContainerSpace ?? .zero,
                                     markers: markers, oldWords: oldWords)
            }
            elements.append(element)
        }
        return elements
    }

    /// In the order a listener reaches for them: the host's (listen, bookmark, highlight, my
    /// note, copy, share), then the old words and the Geneva notes of this verse, then the full
    /// verse menu and the controls.
    private func customActions(for ref: VerseRef, frame: CGRect, markers: [MarkerSpan],
                               oldWords: [OldWordSpan]) -> [UIAccessibilityCustomAction] {
        var list = actions?.pageVerseActions(for: ref, source: self, rect: frame) ?? []
        // One action per old word, read out where VoiceOver is: "wot: know".
        var named = Set<String>()
        for word in oldWords where named.insert(word.printed.lowercased()).inserted {
            list.append(UIAccessibilityCustomAction(name: String(localized: "Meaning of \(word.printed)")) { _ in
                UIAccessibility.post(notification: .announcement,
                                     argument: OldWordMeaning.spoken(word: word.printed, entry: word.entry))
                return true
            })
        }
        for marker in markers {
            list.append(UIAccessibilityCustomAction(name: String(localized: "Note \(marker.key)")) { [weak self] _ in
                guard let self else { return false }
                actions?.pageRequestsNotes(for: marker, in: chapterRef)
                return true
            })
        }
        list.append(UIAccessibilityCustomAction(name: String(localized: "Verse options")) { [weak self] _ in
            self?.actions?.pageRequestsSelection(ref)
            return self != nil
        })
        // The same as a tap in the middle of the page, which VoiceOver has no way to make.
        let controlsShown = actions?.pageControlsVisible ?? false
        list.append(UIAccessibilityCustomAction(name: controlsShown ? String(localized: "Hide controls") : String(localized: "Show controls")) {
            [weak self] _ in
            guard let actions = self?.actions else { return false }
            actions.pageRequestsControlsToggle()
            return true
        })
        return list
    }

    /// This page's element for a verse, if the verse is on it.
    func accessibilityElement(for verse: VerseRef) -> UIAccessibilityElement? {
        (accessibilityElements as? [UIAccessibilityElement])?
            .first { ($0 as? VerseAccessibilityElement)?.ref == verse }
    }

    private func union(_ rects: [CGRect]) -> CGRect {
        rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: actions?.pageRequestsTurn(forward: true) ?? false
        case .right, .previous: actions?.pageRequestsTurn(forward: false) ?? false
        default: false
        }
    }
}

/// A verse for VoiceOver. A double-tap opens Verse options here instead of being sent as a tap
/// at the element's centre, which on a short verse near the edge would turn the page. Its
/// value (what is saved for the verse) and its custom actions are worked out when VoiceOver
/// asks for them.
final class VerseAccessibilityElement: UIAccessibilityElement {
    var ref: VerseRef?
    var onActivate: (() -> Void)?
    var savedSummary: (() -> String?)?
    var customActions: (() -> [UIAccessibilityCustomAction])?
    override func accessibilityActivate() -> Bool {
        guard let onActivate else { return false }
        onActivate()
        return true
    }

    override var accessibilityValue: String? {
        get { savedSummary?() ?? super.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { customActions?() ?? super.accessibilityCustomActions }
        set { super.accessibilityCustomActions = newValue }
    }
}

/// The highlights of one page, under everything else on it: a rounded band behind each line of
/// each highlighted verse. With Differentiate Without Colour or Increase Contrast on, each band
/// also carries a solid bar along its bottom edge in the highlight's colour at full strength,
/// so a highlight shows by more than a faint change of hue.
private final class HighlightBandsView: UIView {
    struct Band {
        /// In the page's coordinates.
        let rect: CGRect
        let fill: UIColor
        let bar: UIColor
    }

    /// The view reaches this far past the page on every side: a band is a little wider than
    /// its text, and the band of the last line may end a point below the text container.
    private static let bleed: CGFloat = 6

    private let bands: [Band]
    private let metrics: TextBand

    init(bands: [Band], pageSize: CGSize, metrics: TextBand) {
        self.bands = bands
        self.metrics = metrics
        super.init(frame: CGRect(origin: .zero, size: pageSize).insetBy(dx: -Self.bleed, dy: -Self.bleed))
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
        // Drawn again when either setting that asks for the bar changes.
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(cueSettingChanged),
                           name: UIAccessibility.differentiateWithoutColorDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(cueSettingChanged),
                           name: UIAccessibility.darkerSystemColorsStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func cueSettingChanged() {
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let showBar = UIAccessibility.shouldDifferentiateWithoutColor || UIAccessibility.isDarkerSystemColorsEnabled
        context.translateBy(x: Self.bleed, y: Self.bleed)
        for band in bands {
            let path = UIBezierPath(roundedRect: band.rect, cornerRadius: metrics.cornerRadius)
            band.fill.setFill()
            path.fill()
            guard showBar else { continue }
            // Clipped to the band, so the bar takes the band's rounded bottom corners.
            context.saveGState()
            path.addClip()
            band.bar.setFill()
            context.fill(CGRect(x: band.rect.minX, y: band.rect.maxY - metrics.barHeight,
                                width: band.rect.width, height: metrics.barHeight))
            context.restoreGState()
        }
    }
}

/// Draws the glyphs of one page from the chapter's layout manager, on a transparent layer so
/// the bands under it show through. The text carries no background attribute, so there is no
/// background pass.
private final class PageGlyphView: UIView {
    private let chapter: PaginatedChapter
    private let pageIndex: Int

    init(chapter: PaginatedChapter, pageIndex: Int) {
        self.chapter = chapter
        self.pageIndex = pageIndex
        super.init(frame: CGRect(origin: .zero, size: chapter.pageSize))
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentMode = .topLeft
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        isOpaque = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        chapter.layoutManager.drawGlyphs(forGlyphRange: chapter.glyphRanges[pageIndex], at: .zero)
    }
}
