import GenevaCore
import Observation
import SwiftUI
import UIKit

/// What the reader tells the controls laid over it. The reader works these out from the same
/// insets and spread decision as its pages, so the bar never disagrees with the page under it
/// and does not move when the controls show (the reader keeps its insets then).
@Observable
final class ReaderReport {
    /// The player bar's frame in the reader's coordinates, which are the window's. nil until
    /// the reader has laid out.
    private(set) var barFrame: CGRect?
    /// Where Play in the controls starts: the first word on the page showing.
    @ObservationIgnored var firstWordOnPage: () -> (verse: VerseRef, word: Int?)? = { nil }

    /// Height the controls' top bar takes below the safe area, and their bottom bar above it
    /// (bar plus its padding), as last measured. The reader keeps this much of the page clear
    /// while the controls are held on screen for VoiceOver or Switch Control.
    private(set) var chromeTop: CGFloat = 0
    private(set) var chromeBottom: CGFloat = 0

    /// Set when VoiceOver should move to the player: listening was started from a verse, or the
    /// page turned with the voice and took away the verse VoiceOver was on. The player takes
    /// the focus and clears it.
    var playerFocusPending = false

    func requestPlayerFocus() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        playerFocusPending = true
    }

    func setBarFrame(_ frame: CGRect) {
        if barFrame != frame { barFrame = frame }
    }

    func setChrome(top: CGFloat? = nil, bottom: CGFloat? = nil) {
        if let top, chromeTop != top { chromeTop = top }
        if let bottom, chromeBottom != bottom { chromeBottom = bottom }
    }
}

/// Places the player bar at the bottom of the window, inside the safe area, in the band the
/// reader leaves free for it. On a spread it sits under the left page so it never crosses the
/// fold; the decision comes only from the size and insets the reader is given.
struct PlayerBarHost: View {
    @Environment(ReaderReport.self) private var report

    /// Widest the bar gets: past this its few controls just spread apart.
    static let maxWidth: CGFloat = 520
    /// Space kept clear either side of the window's centre line on a spread.
    static let foldClearance: CGFloat = 28
    static let sideMargin: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            // The reader lays out before any session can open; the fallback only covers a
            // first frame that comes before it.
            let frame = report.barFrame ?? Self.barFrame(size: proxy.size, insets: .zero, leftPage: nil)
            PlayerBar()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
        // Window coordinates, the same as the reader's.
        .ignoresSafeArea()
    }

    /// The bar's frame in a window of `size` with these safe-area insets. `leftPage` is the
    /// left text column when the reader shows a spread, else nil. Leading and trailing insets
    /// are read separately because one edge can carry a large inset and the other none.
    static func barFrame(size: CGSize, insets: UIEdgeInsets, leftPage: CGRect?) -> CGRect {
        let height = CGFloat(PlayerBarMetrics.height)
        let y = max(0, size.height - insets.bottom - height)
        let lo = insets.left + sideMargin
        let hi = max(lo + 1, size.width - insets.right - sideMargin)
        if let leftPage {
            let leftEnd = min(hi, max(lo + 1, size.width / 2 - foldClearance))
            let width = min(leftEnd - lo, maxWidth)
            let x = min(max(leftPage.midX - width / 2, lo), leftEnd - width)
            return CGRect(x: x, y: y, width: width, height: height)
        }
        let width = min(hi - lo, maxWidth)
        return CGRect(x: lo + (hi - lo - width) / 2, y: y, width: width, height: height)
    }
}
