import GenevaCore
import SwiftUI
import WatchKit

/// A chapter on the wrist: opens at a verse, which is marked, and scrolls with the Digital Crown.
/// Serif type that follows the watch's text size; the chapter before and after at the end, and
/// "Listen on iPhone" from the verse it opened at.
struct WristReader: View {
    let start: VerseRef

    @Environment(WatchBible.self) private var bible
    @Environment(PhoneLink.self) private var phone
    @State private var chapter: ChapterRef
    /// The verse to mark and open at; none after moving to another chapter.
    @State private var focus: Int?

    private let palette = ThemePalette.night

    init(start: VerseRef) {
        self.start = start
        _chapter = State(initialValue: start.chapterRef)
        _focus = State(initialValue: start.verse)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    content
                }
                .padding(.horizontal, 2)
            }
            .task(id: chapter) {
                proxy.scrollTo(focus.map(VerseAnchor.verse) ?? .top, anchor: .top)
            }
        }
        .navigationTitle(bible.store?.book(chapter.book)?.name ?? "")
        .tint(palette.accent.watchColor)
    }

    @ViewBuilder
    private var content: some View {
        Text(bible.title(chapter))
            .font(.system(.headline, design: .serif))
            .foregroundStyle(palette.accent.watchColor)
            .id(VerseAnchor.top)
        if let text = bible.store?.chapter(chapter) {
            if let title = text.title {
                Text(title)
                    .font(.system(.footnote, design: .serif).italic())
                    .foregroundStyle(.secondary)
            }
            ForEach(text.verses) { verse in
                VerseRow(number: verse.n, text: bible.text(verse), marked: verse.n == focus, accent: palette.accent.watchColor)
                    .id(VerseAnchor.verse(verse.n))
            }
        }
        Button {
            phone.listen(from: VerseRef(book: chapter.book, chapter: chapter.chapter, verse: focus ?? 1))
            WKInterfaceDevice.current().play(.click)
        } label: {
            Label("Listen on iPhone", systemImage: "iphone.radiowaves.left.and.right")
        }
        .padding(.top, 6)
        if phone.unreachable {
            Text("Your iPhone could not be reached. Open the app there and try again.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        HStack {
            if let before = bible.store?.previousChapter(before: chapter) {
                Button {
                    move(to: before)
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .accessibilityLabel(Text("Previous chapter"))
            }
            if let after = bible.store?.nextChapter(after: chapter) {
                Button {
                    move(to: after)
                } label: {
                    Image(systemName: "chevron.forward")
                }
                .accessibilityLabel(Text("Next chapter"))
            }
        }
    }

    private func move(to other: ChapterRef) {
        focus = nil
        chapter = other
        WKInterfaceDevice.current().play(.click)
    }
}

private enum VerseAnchor: Hashable {
    case top
    case verse(Int)
}

/// One verse: its number small in the accent colour, the words in serif. The verse the reader
/// opened at sits on a faint accent band.
private struct VerseRow: View {
    let number: Int
    let text: String
    let marked: Bool
    let accent: Color

    var body: some View {
        Text("\(Text("\(number)").font(.system(.caption2, design: .serif).weight(.semibold)).foregroundStyle(accent))\u{2002}\(text)")
            .font(.system(.body, design: .serif))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, marked ? 4 : 0)
            .padding(.horizontal, marked ? 6 : 0)
            .background {
                if marked {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(accent.opacity(0.18))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Verse \(number). \(text)"))
    }
}
