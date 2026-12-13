import GenevaCore
import UIKit

/// One item of the page view controller: a single text page (narrow window) or a spread of two
/// (wide window): the next text page, a notes page, or a blank page after Revelation 22.
final class SpreadViewController: UIViewController {
    enum Right {
        case page(PageAddress, PaginatedChapter)
        case notes(NotesContent)
        case blank
    }

    let left: PageAddress
    let leftChapter: PaginatedChapter
    let right: Right?
    let geometry: ReaderGeometry
    let style: ReaderStyle
    weak var actions: ReaderPageActions?
    private let marks: ReadAlongMarks?

    private(set) var pageViews: [TextPageView] = []
    private(set) var notesView: NotesPageView?
    private var footers: [FooterView] = []
    private let gutterRule = UIView()
    private var selection: VerseRef?

    init(left: PageAddress, leftChapter: PaginatedChapter, right: Right?, geometry: ReaderGeometry,
         style: ReaderStyle, actions: ReaderPageActions?, selection: VerseRef?, marks: ReadAlongMarks? = nil) {
        self.left = left
        self.leftChapter = leftChapter
        self.right = right
        self.geometry = geometry
        self.style = style
        self.actions = actions
        self.selection = selection
        self.marks = marks
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let root = SpreadRootView()
        root.actions = actions
        root.backgroundColor = style.background

        // A single page reads as a right-hand page; on a spread each page's outer margin is
        // the one away from the gutter.
        let leftPage = TextPageView(chapter: leftChapter, pageIndex: left.pageIndex, style: style,
                                    outerEdge: geometry.isSpread ? .left : .right,
                                    outerMargin: geometry.outerMargin)
        pageViews.append(leftPage)
        footers.append(FooterView(leading: leftChapter.typeset.title,
                                  trailing: Self.position(leftPage.pageIndex, of: leftChapter), style: style))

        switch right {
        case .page(let address, let chapter):
            let page = TextPageView(chapter: chapter, pageIndex: address.pageIndex, style: style, outerEdge: .right,
                                    outerMargin: geometry.outerMargin)
            pageViews.append(page)
            footers.append(FooterView(leading: chapter.typeset.title,
                                      trailing: Self.position(page.pageIndex, of: chapter), style: style))
        case .notes(let content):
            let notes = NotesPageView(content: content, style: style)
            notes.actions = actions
            notesView = notes
            footers.append(FooterView(leading: String(localized: "Notes"), trailing: content.footerLabel, style: style, isNotes: true))
        case .blank, nil:
            break
        }

        for page in pageViews {
            page.actions = actions
            page.setSelection(selection)
            marks?.register(page)
            root.addSubview(page)
        }
        if let notesView { root.addSubview(notesView) }
        footers.forEach(root.addSubview)

        gutterRule.backgroundColor = style.rule
        gutterRule.isHidden = geometry.gutter == nil
        gutterRule.isAccessibilityElement = false
        root.addSubview(gutterRule)

        // Reading order: left page, its footer, then the right page and its footer.
        var order: [Any] = [pageViews[0], footers[0]]
        if pageViews.count > 1 { order.append(pageViews[1]) }
        if let notesView { order.append(notesView) }
        if footers.count > 1 { order.append(footers[1]) }
        root.accessibilityElements = order
        view = root
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let frames = geometry.textFrames
        if let first = pageViews.first { first.frame = frames[0] }
        if pageViews.count > 1, frames.count > 1 { pageViews[1].frame = frames[1] }
        if let notesView, frames.count > 1 { notesView.frame = frames[1] }
        for (footer, frame) in zip(footers, geometry.footerFrames) { footer.frame = frame }
        if let gutter = geometry.gutter {
            let hairline = 1 / max(traitCollection.displayScale, 1)
            gutterRule.frame = CGRect(x: gutter.midX - hairline / 2, y: gutter.minY + gutter.height * 0.1,
                                      width: hairline, height: gutter.height * 0.8)
        }
    }

    // MARK: Queries for the host (points in this controller's view)

    /// The verse at the top of the left page and how far into it the page starts.
    func topVerse() -> (VerseRef, Double)? {
        guard let top = leftChapter.topVerse(ofPage: left.pageIndex) else { return nil }
        return (VerseRef(book: left.book, chapter: left.chapter, verse: top.number), top.fraction)
    }

    func marker(at point: CGPoint) -> (MarkerSpan, ChapterRef)? {
        for page in pageViews {
            let local = view.convert(point, to: page)
            // Allow the hit area to reach a little past the column edge.
            guard page.bounds.insetBy(dx: -22, dy: -22).contains(local) else { continue }
            if let marker = page.marker(near: local) { return (marker, page.chapterRef) }
        }
        return nil
    }

    /// The marked old word under `point`, with its rectangle in this controller's view.
    func oldWord(at point: CGPoint) -> (OldWordSpan, VerseRef, CGRect)? {
        for page in pageViews {
            let local = view.convert(point, to: page)
            guard page.bounds.insetBy(dx: -8, dy: -8).contains(local),
                  let (word, rect) = page.oldWord(at: local) else { continue }
            let verse = VerseRef(book: page.chapterRef.book, chapter: page.chapterRef.chapter, verse: word.verse)
            return (word, verse, page.convert(rect, to: view))
        }
        return nil
    }

    /// The verse whose personal-note margin mark is under `point`.
    func personalNote(at point: CGPoint) -> VerseRef? {
        for page in pageViews {
            if let verse = page.personalNote(near: view.convert(point, to: page)) { return verse }
        }
        return nil
    }

    func verse(at point: CGPoint) -> VerseRef? {
        for page in pageViews {
            let local = view.convert(point, to: page)
            guard page.bounds.contains(local) else { continue }
            return page.verse(at: local)
        }
        return nil
    }

    func setSelection(_ verse: VerseRef?) {
        selection = verse
        pageViews.forEach { $0.setSelection(verse) }
    }

    /// The element VoiceOver should land on for a verse: that verse on either page, else the
    /// first element of the left page.
    func accessibilityElement(for verse: VerseRef) -> Any? {
        for page in pageViews { if let element = page.accessibilityElement(for: verse) { return element } }
        return pageViews.first?.accessibilityElements?.first
    }

    /// The verses on this spread for VoiceOver, in reading order (a verse broken across two
    /// pages has an element on each).
    var verseElements: [VerseAccessibilityElement] {
        pageViews.flatMap { ($0.accessibilityElements ?? []).compactMap { $0 as? VerseAccessibilityElement } }
    }

    /// The element of exactly this verse, or nil when it is not on the spread.
    func verseElement(for verse: VerseRef) -> VerseAccessibilityElement? {
        verseElements.first { $0.ref == verse }
    }

    /// What VoiceOver lands on when a rotor brings a chapter here: its heading, or the first
    /// thing on the left page.
    var firstElement: Any? { pageViews.first?.accessibilityElements?.first }

    func flash(_ verse: VerseRef, animated: Bool) {
        pageViews.first { $0.contains(verse: verse) }?.flash(verse, animated: animated)
    }

    /// What VoiceOver hears after a turn: "Genesis 1, page 3 of 12". A spread of two text pages
    /// names both: "Genesis 1, pages 3 and 4 of 12", or "Genesis 50, page 9 of 9, and Exodus 1,
    /// page 1 of 5" when the right page opens the next chapter.
    var announcement: String {
        let title = leftChapter.typeset.title
        let leftPage = String(localized: "\(title), page \(left.pageIndex + 1) of \(leftChapter.pageCount)")
        guard case .page(let address, let chapter)? = right else { return leftPage }
        if address.chapterRef == left.chapterRef {
            return String(localized: "\(title), pages \(left.pageIndex + 1) and \(address.pageIndex + 1) of \(leftChapter.pageCount)")
        }
        return String(localized: "\(leftPage), and \(chapter.typeset.title), page \(address.pageIndex + 1) of \(chapter.pageCount)")
    }

    static func position(_ page: Int, of chapter: PaginatedChapter) -> String {
        String(localized: "\(page + 1) of \(chapter.pageCount)")
    }
}

/// The root of a spread. VoiceOver's three-finger swipe goes to the element in focus and then
/// up through the views that hold it, so answering here turns the page from anywhere on the
/// spread (a footer, the heading, a blank page), not only from inside a page of text. It sits
/// below the pager's own scroll view in that chain, so the turn and its announcement are the
/// reader's, whatever the scroll view would have done with the gesture.
private final class SpreadRootView: UIView {
    weak var actions: ReaderPageActions?

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: actions?.pageRequestsTurn(forward: true) ?? false
        case .right, .previous: actions?.pageRequestsTurn(forward: false) ?? false
        default: false
        }
    }
}

/// Reference at the leading side, position in the chapter at the trailing side.
final class FooterView: UIView {
    private let leadingLabel = UILabel()
    private let trailingLabel = UILabel()

    init(leading: String, trailing: String, style: ReaderStyle, isNotes: Bool = false) {
        super.init(frame: .zero)
        for (label, text) in [(leadingLabel, leading), (trailingLabel, trailing)] {
            label.text = text
            label.font = style.footerFont
            label.textColor = style.secondary
            label.adjustsFontForContentSizeCategory = false
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
        trailingLabel.textAlignment = .right
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        accessibilityLabel = isNotes ? String(localized: "Notes, \(trailing)") : String(localized: "\(leading), page \(trailing)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trailingWidth = min(trailingLabel.intrinsicContentSize.width, bounds.width / 2)
        trailingLabel.frame = CGRect(x: bounds.width - trailingWidth, y: 0, width: trailingWidth, height: bounds.height)
        leadingLabel.frame = CGRect(x: 0, y: 0, width: max(0, bounds.width - trailingWidth - 12), height: bounds.height)
    }
}
