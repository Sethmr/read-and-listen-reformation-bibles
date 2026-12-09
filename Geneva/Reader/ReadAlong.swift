import GenevaCore
import UIKit

/// The spoken verse and word as the page marks them.
struct ReadAlongState: Equatable {
    var verse: VerseRef
    /// 0-based over the verse text split on single spaces; nil before the verse's first word.
    var word: Int?
}

/// Colours for the read-along marks. Both are translucent accent laid over whatever is under
/// the text (page or highlight), with the glyphs drawn on top. Alphas chosen so body text stays
/// at least 7:1 on the plain page and at least 4.5:1 over the strongest highlight in every theme
/// (word mark over verse tint over highlight: Night 4.8, Black 4.6, Paper 6.5).
struct ReadAlongColors {
    let verseTint: CGColor
    let word: CGColor
    /// Increase Contrast: an opaque accent edge round the word mark. A stronger fill would
    /// take the text under it below 4.5:1, so the mark gains an edge instead.
    let wordOutline: CGColor?

    init(style: ReaderStyle) {
        let accent = style.accent
        verseTint = accent.withAlphaComponent(0.08).cgColor
        // Paper's accent is a dark brown, so it needs a little more to show behind dark text.
        let wordAlpha: CGFloat = style.isDark ? 0.25 : 0.32
        word = accent.withAlphaComponent(wordAlpha).cgColor
        wordOutline = style.increasedContrast ? accent.cgColor : nil
    }
}

/// One place that knows what is being spoken and every live text page (the pager keeps a few
/// off screen). A change touches only the pages showing the old or new verse, and only moves
/// a few layers: no re-typesetting, no re-pagination, no redraw of the text.
final class ReadAlongMarks {
    private(set) var state: ReadAlongState?
    private let pages = NSHashTable<TextPageView>.weakObjects()

    func register(_ page: TextPageView) {
        pages.add(page)
        if state != nil { page.applyReadAlong(state) }
    }

    func update(_ new: ReadAlongState?) {
        guard new != state else { return }
        let old = state
        state = new
        for page in pages.allObjects where page.isAffected(by: old) || page.isAffected(by: new) {
            page.applyReadAlong(new)
        }
    }
}
