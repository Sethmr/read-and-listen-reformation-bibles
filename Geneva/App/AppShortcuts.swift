#if APP_SHORTCUTS
import AppIntents
import GenevaCore

// Siri and Shortcuts (docs/WIDGETS.md). Three actions, each an App Shortcut Siri knows without
// setup: carry on listening, open today's plan reading, open a book at a chapter. Every app
// target sets APP_SHORTCUTS (the siblings since 1.2); a sibling's titles and dialogs come from its
// Localizable.xcstrings and its Siri phrases from Editions/<id>/Bundle/AppShortcuts.xcstrings
// (tools/edition_strings.py).
//
// The intent type names, `BookEntity.id` (the book's three-letter code) and the phrases are a
// contract with saved shortcuts and with Siri: add to them, never rename.

/// Errors Siri and Shortcuts say aloud or show.
enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case cannotListen(String)
    case noChapter(book: String, chapters: Int)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "The Bible text could not be opened."
        case .cannotListen(let reason): "\(reason)"
        case .noChapter(let book, let chapters) where chapters == 1: "\(book) has one chapter."
        case .noChapter(let book, let chapters): "\(book) has \(chapters) chapters."
        }
    }
}

// MARK: - Continue listening

/// Carries on where listening stopped, or starts at today's plan reading, or, never having
/// listened, at the place being read. Plays in the background, as Now Playing does, so it works
/// with the phone locked; the app shows the same session when it is next opened.
struct ContinueListeningIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Continue Listening"
    static let description = IntentDescription("Carries on reading aloud where you stopped listening.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let links = AppLinks.shared
        guard let model = links.model else { throw ShortcutError.notReady }
        guard links.listen(from: nil) else {
            throw ShortcutError.cannotListen(model.listening.problem?.message
                ?? String(localized: "Listening could not start here."))
        }
        return .result()
    }
}

// MARK: - Today's reading

/// Opens the reader at the next reading of the plan being followed; with no plan being read,
/// opens the list of plans.
struct OpenTodaysReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today's Reading"
    static let description = IntentDescription("Opens the next reading of the plan you are following.")
    static let openAppWhenRun = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    @MainActor
    func perform() async throws -> some IntentResult {
        let links = AppLinks.shared
        guard links.model != nil else { throw ShortcutError.notReady }
        if let today = links.todaysReading {
            links.perform(.read(today.start))
        } else {
            links.openPlans()
        }
        return .result()
    }
}

// MARK: - A book and chapter

/// Opens the reader at a chapter (and, from Shortcuts, a verse) of a book.
struct OpenPassageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open a Passage"
    static let description = IntentDescription("Opens a book of the Bible at a chapter.")
    static let openAppWhenRun = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Book", requestValueDialog: "Which book?")
    var book: BookEntity

    @Parameter(title: "Chapter", inclusiveRange: (1, 150), requestValueDialog: "Which chapter?")
    var chapter: Int

    @Parameter(title: "Verse")
    var verse: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$book) \(\.$chapter)") {
            \.$verse
        }
    }

    init() {}

    init(book: BookEntity, chapter: Int, verse: Int? = nil) {
        self.book = book
        self.chapter = chapter
        self.verse = verse
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let links = AppLinks.shared
        guard let model = links.model else { throw ShortcutError.notReady }
        guard let info = model.store.book(book.id) else { throw ShortcutError.notReady }
        guard (1...info.chapterCount).contains(chapter) else {
            throw ShortcutError.noChapter(book: info.name, chapters: info.chapterCount)
        }
        // A verse past the chapter's end lands on its last verse (the store resolves it).
        links.perform(.read(VerseRef(book: info.id, chapter: chapter, verse: max(1, verse ?? 1))))
        return .result()
    }
}

// MARK: - Books

/// A book of the Bible, named as the edition names it. Its id is the book's three-letter code
/// ("PSA"), the same in every edition and every version.
struct BookEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Book")
    static let defaultQuery = BookQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BookQuery: EntityStringQuery {
    @MainActor
    private func books() -> [BookInfo] { AppLinks.shared.model?.store.books ?? [] }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [BookEntity] {
        let wanted = Set(identifiers)
        return books().filter { wanted.contains($0.id) }.map(BookEntity.init)
    }

    /// The edition's own way of reading a typed book name ("ps", "1 cor", "Song of Songs").
    @MainActor
    func entities(matching string: String) async throws -> [BookEntity] {
        let all = books()
        if let id = AppLinks.shared.model?.parseReference(string)?.chapter.book {
            return all.filter { $0.id == id }.map(BookEntity.init)
        }
        let typed = string.lowercased()
        return all.filter { $0.name.lowercased().contains(typed) }.map(BookEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [BookEntity] { books().map(BookEntity.init) }
}

extension BookEntity {
    init(_ book: BookInfo) { self.init(id: book.id, name: book.name) }
}

// MARK: - Siri phrases

struct GenevaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ContinueListeningIntent(),
            phrases: [
                "Continue listening in \(.applicationName)",
                "Keep listening in \(.applicationName)",
                "Resume \(.applicationName)",
                "Read aloud in \(.applicationName)",
            ],
            shortTitle: "Continue Listening",
            systemImageName: "headphones"
        )
        AppShortcut(
            intent: OpenTodaysReadingIntent(),
            phrases: [
                "Open today's reading in \(.applicationName)",
                "Today's reading in \(.applicationName)",
                "Open my reading plan in \(.applicationName)",
            ],
            shortTitle: "Today's Reading",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: OpenPassageIntent(),
            phrases: [
                "Open \(\.$book) in \(.applicationName)",
                "Read \(\.$book) in \(.applicationName)",
                "Open a book in \(.applicationName)",
            ],
            shortTitle: "Open a Passage",
            systemImageName: "book"
        )
    }
}
#endif
