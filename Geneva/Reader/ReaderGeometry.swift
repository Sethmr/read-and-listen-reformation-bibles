import UIKit

/// Where the text and footers go, from the reader's own size and safe-area insets and nothing
/// else (no screen, orientation, idiom or device checks).
struct ReaderGeometry: Equatable {
    var size: CGSize
    var isSpread: Bool
    /// One frame (narrow) or two (spread, left then right), all the same size.
    var textFrames: [CGRect]
    var footerFrames: [CGRect]
    /// The strip between the two pages of a spread, centred on the window's centre line.
    var gutter: CGRect?
    /// The narrower of the two outer margins: from a text column to the safe area's side edge.
    /// Whatever a page hangs in its outer margin (a personal-note mark) must fit inside this.
    var outerMargin: CGFloat

    var pageSize: CGSize { textFrames.first?.size ?? .zero }

    /// Upper limit of a text column: 31 em is about 66 characters in New York (0.47 em a
    /// character) and about 68 in Charter or Georgia, inside standard 1's 34 em ceiling.
    static let measureEm: CGFloat = 31
    /// A comfortable single measure (about 60 to 66 characters): a window must be wider than
    /// this, and at least `minimumSpreadWidth`, to open as a spread.
    static let comfortableMeasureEm: CGFloat = 30
    static let minimumSpreadWidth: CGFloat = 600
    /// Each page of a spread must still hold standard 1's minimum of 45 characters (about
    /// 21 em); below that one wide page reads better than two cramped ones.
    static let minimumSpreadColumnEm: CGFloat = 21

    static func make(size: CGSize, insets: UIEdgeInsets, em: CGFloat, footerHeight: CGFloat) -> ReaderGeometry {
        let width = size.width, height = size.height
        let available = max(0, width - insets.left - insets.right)
        let measure = (measureEm * em).rounded(.down)
        // A window narrower than 440 pt (an ordinary phone upright) gives the text all the width
        // it can: 16 pt margins. From 440 pt (the iPhone Duo's outer screen is 466 pt) the
        // margins are 24 pt, and 28 pt from 480 pt.
        let margin: CGFloat = available < 440 ? 16 : (available < 480 ? 24 : 28)

        let top = (insets.top + max(16, (em * 0.8).rounded())).rounded()
        let footerY = (height - max(insets.bottom, 10) - footerHeight - 6).rounded(.down)
        let textBottom = footerY - max(10, (em * 0.6).rounded())
        let textHeight = max(1, (textBottom - top).rounded(.down))

        // Spread: the gutter sits on the window's centre line (the fold), about 2 x the outer
        // margin wide, and the two equal columns hug it; any extra width goes to the outer margins.
        let gutterWidth = 2 * margin
        let centre = (width / 2).rounded()
        let spreadColumn = min(centre - gutterWidth / 2 - insets.left - margin,
                               width - centre - gutterWidth / 2 - insets.right - margin,
                               measure).rounded(.down)
        let wide = available >= minimumSpreadWidth
            && available - 2 * margin > comfortableMeasureEm * em
            && spreadColumn >= minimumSpreadColumnEm * em

        if wide {
            let left = CGRect(x: centre - gutterWidth / 2 - spreadColumn, y: top, width: spreadColumn, height: textHeight)
            let right = CGRect(x: centre + gutterWidth / 2, y: top, width: spreadColumn, height: textHeight)
            return ReaderGeometry(
                size: size, isSpread: true, textFrames: [left, right],
                footerFrames: [left, right].map { CGRect(x: $0.minX, y: footerY, width: $0.width, height: footerHeight) },
                gutter: CGRect(x: centre - gutterWidth / 2, y: top, width: gutterWidth, height: textHeight),
                outerMargin: max(0, min(left.minX - insets.left, width - insets.right - right.maxX)))
        }

        let column = max(1, min(available - 2 * margin, measure).rounded(.down))
        let x = (insets.left + (available - column) / 2).rounded()
        let frame = CGRect(x: x, y: top, width: column, height: textHeight)
        return ReaderGeometry(size: size, isSpread: false, textFrames: [frame],
                              footerFrames: [CGRect(x: x, y: footerY, width: column, height: footerHeight)],
                              gutter: nil,
                              outerMargin: max(0, min(x - insets.left, width - insets.right - frame.maxX)))
    }
}
