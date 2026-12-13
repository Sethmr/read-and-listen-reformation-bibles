import GenevaCore
import SwiftUI

/// Top and bottom bars over the page. Laid out inside whatever safe area the window gives,
/// so it works on the narrow outer screen and the wide inner one alike.
struct ChromeOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(ReaderReport.self) private var report
    let open: (ChromeRoute) -> Void
    /// A line shown above the bottom bar, or nil. RootView passes the first-run hint here.
    var hint: String?

    /// Padding above the top bar and below the bottom bar.
    private static let edgePadding: CGFloat = 8
    /// Clear space kept between a bar and the page text when the page makes room for the bars.
    private static let pageGap: CGFloat = 6

    var body: some View {
        VStack(spacing: 8) {
            TopBar(open: open)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    report.setChrome(top: $0 + Self.edgePadding + Self.pageGap)
                }
            Spacer(minLength: 0)
            if let hint {
                ChromeHint(text: hint)
            }
            BottomBar()
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    report.setChrome(bottom: $0 + Self.edgePadding + Self.pageGap)
                }
                // The player bar holds the bottom of the safe area; the chapter bar sits above it.
                .padding(.bottom, model.listening.isActive ? CGFloat(PlayerBarMetrics.height) : 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, Self.edgePadding)
        // The bars stop growing here so they still fit a narrow window. Past this size a long
        // press on a control shows it large (the Large Content Viewer).
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// Minimum hit target for every control.
let chromeHitSize: CGFloat = 44

/// Marks the controls of the bars over the page, whose type stops growing at a set size and
/// shows large in the Large Content Viewer instead (docs/ACCESSIBILITY.md, "Larger Text"). The
/// accessibility tests tell them apart by it.
enum BarIdentifier {
    static let capped = "bar-capped"
}

/// A quiet line of help in the same glass as the bars.
private struct ChromeHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .chromeGlass(in: .rect(cornerRadius: 18))
            .frame(maxWidth: 420)
            .accessibilityShowsLargeContentViewer { Text(text) }
    }
}

private struct ChromeIconButton: View {
    let systemImage: String
    let label: String
    /// Other names Voice Control answers to, besides `label` ("Settings" for "Reading settings").
    var spoken: [String] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .frame(minWidth: chromeHitSize, minHeight: chromeHitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
        .accessibilityInputLabels([label] + spoken)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemImage) }
        .accessibilityIdentifier(BarIdentifier.capped)
    }
}

private struct TopBar: View {
    @Environment(AppModel.self) private var model
    let open: (ChromeRoute) -> Void

    var body: some View {
        ChromeGlassContainer(spacing: 8) {
            // The chapter title is also the way into the book picker, so on a narrow window
            // the less used buttons fold into a menu before the title is cut short.
            ViewThatFits(in: .horizontal) {
                row(folded: 0)
                row(folded: 2)
                row(folded: 3)
            }
        }
    }

    /// `folded` is how many of Search, Saved and Settings (counted from the end) go in a menu.
    private func row(folded: Int) -> some View {
        HStack(spacing: 8) {
            if model.canGoBack {
                ChromeIconButton(systemImage: "chevron.backward", label: String(localized: "Back")) { model.goBack() }
                    .chromeGlass(in: .circle, interactive: true)
            }
            titleButton
                .layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                // Shown whenever the voice is bundled; dimmed where there is nothing to play.
                if model.listening.isAvailable {
                    ListenButton()
                }
                let items = Array(routes.dropLast(folded))
                let menu = Array(routes.suffix(folded))
                ForEach(items, id: \.route) { item in
                    ChromeIconButton(systemImage: item.systemImage, label: item.label, spoken: item.spoken) { open(item.route) }
                        .accessibilityHint(item.hint)
                }
                if !menu.isEmpty {
                    Menu {
                        ForEach(menu, id: \.route) { item in
                            Button(item.label, systemImage: item.systemImage) { open(item.route) }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.medium))
                            .frame(minWidth: chromeHitSize, minHeight: chromeHitSize)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                    .accessibilityLabel("More")
                    .accessibilityShowsLargeContentViewer { Label("More", systemImage: "ellipsis") }
                    .accessibilityIdentifier(BarIdentifier.capped)
                }
            }
            .padding(.horizontal, 4)
            .chromeGlass(in: .capsule, interactive: true)
        }
    }

    private struct RouteItem {
        let route: ChromeRoute
        let systemImage: String
        /// The title of the sheet the button opens, word for word, so the name heard or shown
        /// on the button is the name at the top of the next screen.
        let label: String
        /// What is in the sheet, where the title alone does not say. Empty for none.
        var hint = ""
        /// Shorter names for Voice Control.
        var spoken: [String] = []
    }

    private var routes: [RouteItem] {
        [RouteItem(route: .search, systemImage: "magnifyingglass", label: String(localized: "Search")),
         RouteItem(route: .saved, systemImage: "bookmark", label: String(localized: "Saved"),
                   hint: String(localized: "Bookmarks, highlights and my notes")),
         RouteItem(route: .settings, systemImage: "textformat.size", label: String(localized: "Reading settings"),
                   spoken: [String(localized: "Settings")])]
    }

    private var titleButton: some View {
        let title = model.format(model.position.chapterRef)
        return Button { open(.library) } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: chromeHitSize)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .chromeGlass(in: .capsule, interactive: true)
        // The label is the text on the button (the chapter); the sheet it opens is "Books".
        .accessibilityLabel(title)
        .accessibilityInputLabels([title, String(localized: "Books")])
        .accessibilityHint("Opens Books, to choose a book and chapter")
        .accessibilityShowsLargeContentViewer { Text(title) }
        .accessibilityIdentifier(BarIdentifier.capped)
    }
}

private struct BottomBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chapter = model.position.chapterRef
        let previous = model.store.previousChapter(before: chapter)
        let next = model.store.nextChapter(after: chapter)
        ChromeGlassContainer(spacing: 8) {
            HStack(spacing: 8) {
                ChromeIconButton(systemImage: "chevron.left", label: String(localized: "Previous chapter"),
                                 spoken: [String(localized: "Previous")]) {
                    if let previous { model.go(to: previous) }
                }
                .disabled(previous == nil)
                .opacity(previous == nil ? 0.35 : 1)
                .chromeGlass(in: .circle, interactive: true)

                BookProgress()
                    .frame(maxWidth: 420)
                    .chromeGlass(in: .capsule)

                ChromeIconButton(systemImage: "chevron.right", label: String(localized: "Next chapter"),
                                 spoken: [String(localized: "Next")]) {
                    if let next { model.go(to: next) }
                }
                .disabled(next == nil)
                .opacity(next == nil ? 0.35 : 1)
                .chromeGlass(in: .circle, interactive: true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Resumes listening, or starts it at the top of the page, or plays and pauses an open session.
private struct ListenButton: View {
    @Environment(AppModel.self) private var model
    @Environment(ReaderReport.self) private var report
    @State private var problem: String?

    var body: some View {
        let listening = model.listening
        let playing = listening.isActive && listening.isPlaying
        // An open session can always be played and paused. With none open, there must be a
        // recording for the place being read (`canListen` checks the verse and its audio
        // file); without one the button is dimmed and says why, instead of failing when pressed.
        // A book whose narration is not downloaded yet keeps the button lit: pressing it offers
        // the download (docs/NARRATION_DOWNLOAD.md).
        let offersDownload = !listening.isActive && model.needsNarrationDownload(at: model.position)
        let canUse = listening.isActive || offersDownload || listening.canListen(at: model.position)
        let resumes = !listening.isActive && !offersDownload
            && listening.resumePoint.map({ $0.verse.chapterRef == model.position.chapterRef }) == true
        let label = listening.isActive ? (playing ? String(localized: "Pause") : String(localized: "Play"))
            : resumes ? String(localized: "Continue listening") : String(localized: "Listen")
        ChromeIconButton(systemImage: playing ? "pause.fill" : "play.fill", label: label) {
            if offersDownload {
                model.narration.offer()
            } else if listening.isActive {
                listening.togglePlay()
            } else if listening.resumePoint.map({ $0.verse.chapterRef == model.position.chapterRef }) == true,
                      listening.resume() {
                // Resumes where listening stopped when that is in the chapter being read;
                // elsewhere it starts at the first word on the page.
            } else if !startOnPage(listening) {
                problem = listening.problem?.message ?? String(localized: "Listening could not start here.")
            }
        }
        .disabled(!canUse)
        .opacity(canUse ? 1 : 0.35)
        // Where it will start, so a listener knows before pressing: "Psalm 23, verse 4".
        .accessibilityValue(canUse && !offersDownload ? startPlace(listening, resumes: resumes) : "")
        .accessibilityInputLabels([label, String(localized: "Listen"), String(localized: "Play")])
        .accessibilityHint(offersDownload ? String(localized: "Offers to download the narration.")
                           : canUse ? "" : String(localized: "There is no recording for this chapter."))
        // Still reached when playing cannot start, as during a phone call.
        .alert("Cannot listen", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func startPlace(_ listening: ListeningModel, resumes: Bool) -> String {
        if listening.isActive { return listening.currentVerse.map { model.spoken($0) } ?? "" }
        if resumes, let point = listening.resumePoint { return model.spoken(point.verse) }
        return model.spoken(report.firstWordOnPage()?.verse ?? model.position)
    }

    /// From the first word on the page, so a page that begins mid-verse does not start (and
    /// turn back to) the part of the verse on the page before.
    private func startOnPage(_ listening: ListeningModel) -> Bool {
        if let place = report.firstWordOnPage() { return listening.start(at: place.verse, word: place.word) }
        return listening.start(at: model.position)
    }
}

/// A quiet line of progress through the current book.
private struct BookProgress: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ref = model.position
        let book = model.store.book(ref.book)
        let count = max(book?.chapterCount ?? 1, 1)
        let fraction = progress(ref: ref, book: book, count: count)
        VStack(spacing: 5) {
            Text("Chapter \(ref.chapter) of \(count)")
                .font(.footnote)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Capsule()
                .fill(.primary.opacity(0.18))
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.secondary)
                            .frame(width: max(3, proxy.size.width * fraction))
                    }
                }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: chromeHitSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chapter \(ref.chapter) of \(count) in \(book?.name ?? ref.book)")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent through the book")
        .accessibilityShowsLargeContentViewer { Text("Chapter \(ref.chapter) of \(count)") }
        .accessibilityIdentifier(BarIdentifier.capped)
    }

    private func progress(ref: VerseRef, book: BookInfo?, count: Int) -> Double {
        let verses = book?.verseCounts[safeIndex: ref.chapter - 1] ?? 1
        let within = Double(max(ref.verse - 1, 0)) / Double(max(verses, 1))
        return min(max((Double(ref.chapter - 1) + within) / Double(count), 0), 1)
    }
}

private extension Array {
    subscript(safeIndex index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
