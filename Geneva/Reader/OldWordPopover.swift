import GenevaCore
import SwiftUI
import UIKit

/// The meaning of an old word, in the words VoiceOver speaks and the popover shows.
enum OldWordMeaning {
    /// "wot: know".
    static func spoken(word: String, entry: GlossaryEntry) -> String {
        String(localized: "\(word): \(entry.meaning)")
    }
}

/// A tap on a marked old word shows this, anchored to the word: the word as printed and its
/// meaning, in the reader's own face and size. The system's own popover surface (light or dark
/// with the theme) lifts it off the page, so it never reads as part of the text. Nothing else,
/// no buttons: a tap anywhere outside closes it (docs/GLOSSARY.md, "The screen").
final class OldWordPopoverController: UIHostingController<OldWordCard> {
    init(word: OldWordSpan, style: ReaderStyle) {
        let card = OldWordCard(word: word.printed, meaning: word.entry.meaning, font: style.bodyFont)
        super.init(rootView: card)
        view.backgroundColor = .clear
        let width = min(320, max(200, style.em * 16))
        // As narrow as the words allow, up to `width`; a long meaning wraps. Measured on a copy
        // that does not stretch, then shown in one that keeps the words at the leading edge.
        var measured = card
        measured.fills = false
        let fitted = UIHostingController(rootView: measured)
            .sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        preferredContentSize = CGSize(width: max(120, min(width, ceil(fitted.width))), height: ceil(fitted.height))
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

struct OldWordCard: View {
    let word: String
    let meaning: String
    let font: UIFont
    /// Stretch to the popover's width, words at the leading edge.
    var fills = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(word)
                .font(Font(font).italic())
                .foregroundStyle(.secondary)
            Text(meaning)
                .font(Font(font))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: fills ? .infinity : nil, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(word): \(meaning)"))
    }
}
