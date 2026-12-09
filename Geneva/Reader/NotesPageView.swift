import GenevaCore
import UIKit

/// The Geneva notes for the verses on one text page, as the right-hand page of a spread.
struct NotesContent {
    struct Item {
        let verse: Int
        let key: String
        let anchor: String?
        let text: String
    }

    let chapter: ChapterRef
    /// Verses whose notes this page shows (the verses on the left page).
    let verses: [Int]
    /// The book's Argument, given with the opening page of chapter 1.
    let argument: String?
    let items: [Item]
    /// "Genesis 1:1–5" for the footer.
    let footerLabel: String
}

/// Notes set as a quiet column that scrolls when it is long.
final class NotesPageView: UIView {
    let content: NotesContent
    weak var actions: ReaderPageActions?
    private let textView = UITextView()
    private var itemRanges: [String: NSRange] = [:]

    init(content: NotesContent, style: ReaderStyle) {
        self.content = content
        super.init(frame: .zero)
        backgroundColor = style.background
        isOpaque = true

        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = true
        textView.alwaysBounceVertical = false
        textView.contentInsetAdjustmentBehavior = .never
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.indicatorStyle = style.isDark ? .white : .black
        textView.adjustsFontForContentSizeCategory = false
        textView.attributedText = makeText(style: style)
        addSubview(textView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        textView.frame = bounds
    }

    func shows(_ marker: MarkerSpan, in chapter: ChapterRef) -> Bool {
        chapter == content.chapter && content.verses.contains(marker.verse)
    }

    /// Scrolls the note for a tapped marker into view.
    func reveal(_ marker: MarkerSpan) {
        guard let range = itemRanges["\(marker.verse).\(marker.noteIndex)"] else { return }
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let glyphs = textView.layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = textView.layoutManager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
        let maxOffset = max(0, textView.contentSize.height - textView.bounds.height)
        let y = min(max(0, rect.minY - 8), maxOffset)
        textView.setContentOffset(CGPoint(x: 0, y: y), animated: !UIAccessibility.isReduceMotionEnabled)
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func makeText(style: ReaderStyle) -> NSAttributedString {
        let em = style.em
        let out = NSMutableAttributedString()
        let noteFont = style.font(scale: 0.84)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.35
        paragraph.paragraphSpacing = (em * 0.6).rounded()
        paragraph.hyphenationFactor = 0.6
        let base: [NSAttributedString.Key: Any] = [.font: noteFont, .foregroundColor: style.text, .paragraphStyle: paragraph]

        func heading(_ string: String) {
            let p = NSMutableParagraphStyle()
            p.alignment = .center
            p.paragraphSpacing = (em * 0.7).rounded()
            out.append(NSAttributedString(string: string + "\n", attributes: [
                .font: style.smallCaps(style.font(scale: 0.8)), .foregroundColor: style.secondary,
                .kern: em * 0.06, .paragraphStyle: p,
            ]))
        }

        if let argument = content.argument, !argument.isEmpty {
            heading(String(localized: "The Argument"))
            out.append(NSAttributedString(string: argument + "\n", attributes: base))
            heading(String(localized: "Notes"))
        }

        if content.items.isEmpty {
            let p = NSMutableParagraphStyle()
            p.alignment = .center
            p.paragraphSpacingBefore = (em * 2).rounded()
            out.append(NSAttributedString(string: String(localized: "No notes on this page"), attributes: [
                .font: style.italic(noteFont), .foregroundColor: style.secondary, .paragraphStyle: p,
            ]))
            return out
        }

        let reference: [NSAttributedString.Key: Any] = [
            .font: style.font(scale: 0.7), .foregroundColor: style.secondary, .paragraphStyle: paragraph,
        ]
        let key: [NSAttributedString.Key: Any] = [
            .font: style.italic(style.font(scale: 0.84, weight: .medium)), .foregroundColor: style.accent,
            .paragraphStyle: paragraph,
        ]
        var anchor = base
        anchor[.font] = style.italic(noteFont)

        // Items are in printed order per verse, so a running count per verse is the note index.
        var perVerse: [Int: Int] = [:]
        for (i, item) in content.items.enumerated() {
            let noteIndex = perVerse[item.verse, default: 0]
            perVerse[item.verse] = noteIndex + 1
            let start = out.length
            out.append(NSAttributedString(string: "\(content.chapter.chapter):\(item.verse)\u{2002}", attributes: reference))
            out.append(NSAttributedString(string: item.key + "\u{2002}", attributes: key))
            if let a = item.anchor, !a.isEmpty {
                out.append(NSAttributedString(string: a, attributes: anchor))
                out.append(NSAttributedString(string: "\u{2002}", attributes: base))
            }
            out.append(NSAttributedString(string: item.text + (i + 1 < content.items.count ? "\n" : ""), attributes: base))
            itemRanges["\(item.verse).\(noteIndex)"] = NSRange(location: start, length: out.length - start)
        }
        return out
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: actions?.pageRequestsTurn(forward: true) ?? false
        case .right, .previous: actions?.pageRequestsTurn(forward: false) ?? false
        default: false
        }
    }
}
