import GenevaCore
import SwiftUI
import UIKit

/// The look of the read-along text, from the reader's own settings (theme, typeface) and the
/// large-screen text size.
struct ReadAlongLook: Equatable {
    var palette: ThemePalette
    var font: FontChoice
    var size: CGFloat
    var increasedContrast: Bool
    /// The system's Bold Text: every weight one step heavier.
    var bold = false

    var wordFont: Font { Font(font.unscaledFont(size: size, weight: bold ? .semibold : .regular) as CTFont) }
    var numberFont: Font { Font(font.unscaledFont(size: size * 0.5, weight: bold ? .bold : .semibold) as CTFont) }
    var headingFont: Font { Font(font.unscaledFont(size: size * 0.62, weight: bold ? .bold : .semibold) as CTFont) }
    var titleFont: Font { Font(font.unscaledFont(size: size * 0.62, weight: bold ? .semibold : .regular).withItalic() as CTFont) }

    /// Space around every word, so the mark round the spoken word has room without moving the
    /// words: the gap between words stays one ordinary space.
    var wordPadding: CGFloat { (size * 0.11).rounded() }
    var wordSpacing: CGFloat { max(size * 0.27 - 2 * wordPadding, 2) }
    var lineSpacing: CGFloat { size * 0.32 }
    var verseSpacing: CGFloat { size * 0.42 }

    var text: Color { palette.text.color }
    var secondary: Color { palette.secondary(increasedContrast: increasedContrast).color }
    var accent: Color { palette.accent.color }
    /// The spoken word is drawn in the page colour on a solid accent mark: at least 6.5:1 in
    /// every theme, and plain to a child across the room.
    var spokenText: Color { palette.background.color }
}

/// A chapter as words, with the word being spoken marked, kept on screen as the voice moves.
struct ReadAlongPassage: View {
    let chapter: ChapterRef
    let verses: [ReadAlongVerse]
    let heading: String
    let title: String?
    let look: ReadAlongLook
    /// The verse and word being spoken, when they are in this chapter.
    let spoken: VerseRef?
    let word: Int?
    /// Where to show the chapter from when nothing is being spoken in it.
    let startVerse: VerseRef?
    /// Where on the screen the spoken line sits, from the top (0...1).
    var anchorY: CGFloat = 0.34
    var maxTextWidth: CGFloat = 1500

    @Namespace private var mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var target: ReadAlongWordID? {
        guard let spoken else { return nil }
        return ReadAlongWordID(verse: spoken, word: word ?? 0)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: look.verseSpacing) {
                    VStack(alignment: .leading, spacing: look.size * 0.2) {
                        Text(heading)
                            .font(look.headingFont)
                            .foregroundStyle(look.accent)
                            .textCase(.uppercase)
                            .tracking(look.size * 0.06)
                            .accessibilityAddTraits(.isHeader)
                        if let title {
                            Text(title)
                                .font(look.titleFont)
                                .foregroundStyle(look.secondary)
                        }
                    }
                    .padding(.bottom, look.size * 0.2)
                    .id("top")
                    ForEach(verses) { verse in
                        VerseFlow(verse: verse, look: look,
                                  isSpoken: verse.ref == spoken,
                                  word: verse.ref == spoken ? word : nil,
                                  mark: mark)
                            .equatable()
                    }
                }
                .frame(maxWidth: maxTextWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.top, look.size * 0.7)
                // Room below the last verse, so it too can come up to the reading line.
                .padding(.bottom, 600)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: target)
            }
            .scrollIndicators(.hidden)
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: chapter) { scroll(proxy, animated: false) }
            .onChange(of: target) { scroll(proxy, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        let anchor = UnitPoint(x: 0.5, y: anchorY)
        let to: AnyHashable
        if let target {
            to = target
        } else if let startVerse, startVerse.chapterRef == chapter, startVerse.verse > 1 {
            to = ReadAlongWordID(verse: startVerse, word: 0)
        } else {
            proxy.scrollTo("top", anchor: .top)
            return
        }
        // Words on one line share a place, so scrolling to each word moves the page only when the
        // voice reaches a new line: one calm step up a line at a time.
        if animated && !reduceMotion {
            withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(to, anchor: anchor) }
        } else {
            proxy.scrollTo(to, anchor: anchor)
        }
    }
}

/// One verse: its number, then its words, wrapped to the width.
private struct VerseFlow: View, Equatable {
    let verse: ReadAlongVerse
    let look: ReadAlongLook
    let isSpoken: Bool
    let word: Int?
    let mark: Namespace.ID

    static func == (a: VerseFlow, b: VerseFlow) -> Bool {
        a.verse == b.verse && a.look == b.look && a.isSpoken == b.isSpoken && a.word == b.word
    }

    var body: some View {
        WordFlowLayout(wordSpacing: look.wordSpacing, lineSpacing: look.lineSpacing) {
            Text(verse.ref.verse, format: .number)
                .font(look.numberFont)
                .foregroundStyle(look.secondary)
                .padding(.vertical, look.wordPadding * 0.4)
                .padding(.trailing, look.wordPadding)
            ForEach(Array(verse.words.enumerated()), id: \.offset) { index, text in
                let current = index == word
                Text(text)
                    .font(look.wordFont)
                    .foregroundStyle(current ? look.spokenText : look.text)
                    .padding(.horizontal, look.wordPadding)
                    .padding(.vertical, look.wordPadding * 0.4)
                    .background {
                        if current {
                            RoundedRectangle(cornerRadius: look.size * 0.16, style: .continuous)
                                .fill(look.accent)
                                .matchedGeometryEffect(id: "spoken", in: mark)
                        }
                    }
                    .id(ReadAlongWordID(verse: verse.ref, word: index))
            }
        }
        .padding(.vertical, look.wordPadding * 0.5)
        .padding(.horizontal, look.wordPadding)
        .background {
            // The verse being read, faintly, so a child sees where the sentence runs.
            RoundedRectangle(cornerRadius: look.size * 0.2, style: .continuous)
                .fill(look.accent.opacity(isSpoken ? 0.1 : 0))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Verse \(verse.ref.verse). \(verse.words.joined(separator: " "))"))
    }
}

/// Words left to right, wrapped at the width, each line's words on one baseline.
struct WordFlowLayout: Layout {
    var wordSpacing: CGFloat
    var lineSpacing: CGFloat

    struct Line {
        var range: Range<Int>
        var ascent: CGFloat
        var descent: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let lines = lines(for: subviews, width: width)
        let height = lines.reduce(0) { $0 + $1.ascent + $1.descent } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        let used = lines.map { line in
            line.range.reduce(CGFloat(0)) { $0 + subviews[$1].sizeThatFits(.unspecified).width } + wordSpacing * CGFloat(line.range.count - 1)
        }.max() ?? 0
        return CGSize(width: width.isFinite ? width : used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in line.range {
                let view = subviews[index]
                let size = view.sizeThatFits(.unspecified)
                let baseline = view.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline]
                view.place(at: CGPoint(x: x, y: y + line.ascent - baseline), proposal: ProposedViewSize(size))
                x += size.width + wordSpacing
            }
            y += line.ascent + line.descent + lineSpacing
        }
    }

    private func lines(for subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var start = 0
        var x: CGFloat = 0
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        for index in subviews.indices {
            let view = subviews[index]
            let size = view.sizeThatFits(.unspecified)
            let baseline = view.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline]
            if index > start, x + size.width > width {
                lines.append(Line(range: start..<index, ascent: ascent, descent: descent))
                start = index
                x = 0
                ascent = 0
                descent = 0
            }
            x += size.width + wordSpacing
            ascent = max(ascent, baseline)
            descent = max(descent, size.height - baseline)
        }
        if start < subviews.count {
            lines.append(Line(range: start..<subviews.count, ascent: ascent, descent: descent))
        }
        return lines
    }
}

extension UIFont {
    func withItalic() -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(.traitItalic)) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
