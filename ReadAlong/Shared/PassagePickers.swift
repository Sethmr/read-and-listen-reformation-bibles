import GenevaCore
import SwiftUI

/// Every book, Old Testament then New, as large buttons a remote can move across. Above them,
/// the two quickest ways in: carry on, and today's plan reading. Play/Pause opens the focused book.
struct BookPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(ReadAlongNavigation.self) private var navigation
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large
    @FocusState private var focused: String?

    private var palette: ThemePalette { model.settings.theme.palette }
    /// Sizes that grow with the Text size on Apple TV (`ReadAlongScale.swift`).
    private var metrics: PickerMetrics { PickerMetrics(scale: textSize.interfaceScale) }

    var body: some View {
        let snapshot = WidgetSnapshot(model: model, dayTitle: ReadAlongPlanText.dayTitle)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 48) {
                // On the books' own columns, so Down from Continue lands on Genesis below it.
                LazyVGrid(columns: columns, alignment: .leading, spacing: metrics.spacing) {
                    QuickChoice(id: "books.continue", symbol: "book.pages", label: "Continue",
                                title: snapshot.place.chapterTitle, palette: palette, metrics: metrics) {
                        navigation.read(model.position.chapterRef)
                    }
                    .focused($focused, equals: "continue")
                    if let plan = snapshot.plan, let next = plan.next {
                        QuickChoice(id: "books.today", symbol: "calendar", label: "Today’s reading",
                                    title: next.title, palette: palette, metrics: metrics) {
                            model.go(to: next.start)
                            navigation.read(next.start.chapterRef)
                        }
                        .focused($focused, equals: "today")
                    }
                }
                .tvFocusSection()
                section(String(localized: "Old Testament"), model.store.oldTestament)
                section(String(localized: "New Testament"), model.store.newTestament)
            }
            .padding(.horizontal, metrics.margin)
            .padding(.vertical, 40)
        }
        .scrollClipDisabled()
        .background(palette.background.color.ignoresSafeArea())
        .navigationTitle(Text("Choose a book"))
        .defaultFocus($focused, "continue")
        #if os(tvOS)
        .onPlayPauseCommand {
            if let id = focused, let book = model.store.book(id) { open(book) } else { navigation.resume(model) }
        }
        #endif
    }

    private func section(_ title: String, _ books: [BookInfo]) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title)
                .font(.readAlong(.title3, scale: metrics.scale, weight: .semibold))
                .foregroundStyle(palette.secondary.color)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: metrics.spacing) {
                ForEach(books, id: \.id) { book in
                    Button {
                        open(book)
                    } label: {
                        Text(book.name)
                            .font(.system(size: metrics.bookFont, weight: .medium, design: .serif))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: metrics.bookHeight)
                    }
                    .focused($focused, equals: book.id)
                    .accessibilityIdentifier("book.\(book.id)")
                    .opacity(hasVoice(book) ? 1 : 0.6)
                    .accessibilityHint(hasVoice(book) ? Text("") : Text("This book has no recording."))
                }
            }
            .tvFocusSection()
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: metrics.spacing), count: metrics.bookColumns)
    }

    private func open(_ book: BookInfo) {
        if book.chapterCount == 1 {
            navigation.path.append(.reader(ChapterRef(book: book.id, chapter: 1)))
        } else {
            navigation.path.append(.chapters(book.id))
        }
    }

    private func hasVoice(_ book: BookInfo) -> Bool { model.listening.timing.hasTiming(book.id) }
}

/// A wide card above the books: "Continue, Psalm 23".
private struct QuickChoice: View {
    let id: String
    let symbol: String
    let label: LocalizedStringKey
    let title: String
    let palette: ThemePalette
    var metrics = PickerMetrics()
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6 * metrics.scale) {
                Label(label, systemImage: symbol)
                    .font(.readAlong(.callout, scale: metrics.scale))
                    .foregroundStyle(palette.accent.color)
                    .lineLimit(1)
                Text(title)
                    .font(.system(size: metrics.bookFont, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.text.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, minHeight: metrics.quickHeight, alignment: .leading)
            .background(palette.rule.color.opacity(0.55))
        }
        .accessibilityIdentifier(id)
        #if os(tvOS)
        .buttonStyle(.card)
        #else
        .buttonStyle(.plain)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .hoverEffect()
        #endif
    }
}

/// The chapters of one book as numbers. The chapter being read has the focus when the grid
/// opens. Pushed from the books, or shown over the reader with `choose` (the bar's Chapters),
/// where Back returns to the reader. Play/Pause opens the focused chapter.
struct ChapterPicker: View {
    let book: String
    /// The chapter to focus first; nil for the place's chapter if it is in this book.
    var current: Int?
    var choose: ((ChapterRef) -> Void)?

    @Environment(AppModel.self) private var model
    @Environment(ReadAlongNavigation.self) private var navigation
    @AppStorage(ReadAlongPreferences.textSizeKey) private var textSize: ReadAlongTextSize = .large
    @FocusState private var focused: Int?

    private var palette: ThemePalette { model.settings.theme.palette }
    private var metrics: PickerMetrics { PickerMetrics(scale: textSize.interfaceScale) }

    private var start: Int {
        current ?? (model.position.book == book ? model.position.chapter : 1)
    }

    var body: some View {
        let info = model.store.book(book)
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 36) {
                if choose != nil {
                    // Over the reader there is no navigation title: say which book this is.
                    Text(info?.name ?? book)
                        .font(.system(size: metrics.bookFont * 1.4, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.text.color)
                        .accessibilityAddTraits(.isHeader)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(metrics.chapterSize), spacing: metrics.spacing),
                                         count: metrics.chapterColumns),
                          alignment: .leading, spacing: metrics.spacing) {
                    ForEach(1...max(info?.chapterCount ?? 1, 1), id: \.self) { n in
                        Button {
                            open(n)
                        } label: {
                            Text(n, format: .number)
                                .font(.system(size: metrics.chapterFont, weight: .semibold, design: .serif))
                                .frame(width: metrics.chapterSize - 40, height: metrics.chapterSize - 50)
                        }
                        .focused($focused, equals: n)
                        .id(n)
                        .accessibilityLabel(Text(model.format(ChapterRef(book: book, chapter: n))))
                        .accessibilityIdentifier("chapter.\(n)")
                    }
                }
            }
            .padding(.horizontal, metrics.margin)
            .padding(.vertical, 40)
        }
        .background(palette.background.color.ignoresSafeArea())
        .navigationTitle(Text(info?.name ?? book))
        .defaultFocus($focused, start)
        .task {
            // At the larger text sizes the chapter may be below the screen, where the lazy grid
            // has not made its button yet and the focus would fall on chapter 1: bring it into
            // view first, then give it the focus.
            proxy.scrollTo(start, anchor: .center)
            await Task.yield()
            if focused == nil || focused == 1 { focused = start }
        }
        }
        #if os(tvOS)
        .onPlayPauseCommand { open(focused ?? start) }
        #endif
    }

    private func open(_ n: Int) {
        let chapter = ChapterRef(book: book, chapter: n)
        if let choose { choose(chapter) } else { navigation.path.append(.reader(chapter)) }
    }
}

/// The pickers' sizes at a scale (1 by default; on Apple TV it follows the Text size, see
/// `ReadAlongScale.swift`). Fewer columns as the type grows, so a book's name stays whole.
struct PickerMetrics {
    var scale: CGFloat = 1

    #if os(tvOS)
    private static let baseBookColumns = 5
    private static let baseChapterColumns = 10
    var margin: CGFloat { 90 }
    var spacing: CGFloat { 36 * scale.squareRoot() }
    var bookFont: CGFloat { 34 * scale }
    var bookHeight: CGFloat { 86 * scale }
    var chapterSize: CGFloat { 136 * scale }
    var chapterFont: CGFloat { 40 * scale }
    var quickHeight: CGFloat { 130 * scale }
    #else
    private static let baseBookColumns = 4
    private static let baseChapterColumns = 8
    var margin: CGFloat { 48 }
    var spacing: CGFloat { 16 }
    var bookFont: CGFloat { 20 * scale }
    var bookHeight: CGFloat { 40 * scale }
    var chapterSize: CGFloat { 96 * scale }
    var chapterFont: CGFloat { 26 * scale }
    var quickHeight: CGFloat { 84 * scale }
    #endif

    var bookColumns: Int { max(2, Int((CGFloat(Self.baseBookColumns) / scale).rounded(.down))) }
    var chapterColumns: Int { max(4, Int((CGFloat(Self.baseChapterColumns) / scale).rounded(.down))) }
}

extension View {
    /// A focus section on Apple TV, where the remote moves the focus between groups; nothing
    /// elsewhere.
    @ViewBuilder
    func tvFocusSection() -> some View {
        #if os(tvOS)
        focusSection()
        #else
        self
        #endif
    }
}
