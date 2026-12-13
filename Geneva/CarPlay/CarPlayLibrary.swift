import CarPlay
import GenevaCore
import os

/// The lists on the car screen and what tapping them does.
///
/// Root: "Continue listening" (when there is a place to go back to), then the books under "Old Testament" and
/// "New Testament". A book opens its chapters; a chapter starts listening at its first verse and
/// shows Now Playing. Every phrase here is one the app already has, so the sibling Bibles need no
/// new translations.
final class CarPlayLibrary {
    let root: CPListTemplate

    private let model: AppModel?
    private weak var interface: CPInterfaceController?
    private let log = Logger(subsystem: "com.manugames.geneva", category: "carplay")

    /// Chapter rows on the car screen now, so the chapter being heard carries the playing mark.
    private var chapterItems: [ChapterRef: CPListItem] = [:]
    private var observeTask: Task<Void, Never>?
    /// Before iOS 26 only (`track`): the state last acted on.
    private var shown: State?
    private var closed = false

    /// `interface` is nil only for the DEBUG check (`-genevaCarPlayCheck`), which builds the lists
    /// with no car connected.
    init(model: AppModel?, interface: CPInterfaceController?) {
        self.model = model
        self.interface = interface
        root = CPListTemplate(title: model?.store.edition ?? "", sections: [])
        guard model != nil else {
            root.emptyViewTitleVariants = [String(localized: "The Bible text could not be opened.")]
            return
        }
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = false
        nowPlaying.isAlbumArtistButtonEnabled = false
        root.updateSections(rootSections())
        observe()
    }

    func close() {
        closed = true
        observeTask?.cancel()
        observeTask = nil
        chapterItems.removeAll()
    }

    // MARK: State

    /// What the lists show that can change while they are on screen. The chapter, not the
    /// verse, so a playing session redraws the lists only when it moves into a new chapter.
    struct State: Equatable {
        var isPlaying = false
        /// The chapter of the open session, nil when none is open.
        var chapter: ChapterRef?
        /// With no session open: where "Continue listening" would start.
        var resume: VerseRef?
    }

    private static func state(of listening: ListeningModel) -> State {
        guard listening.isActive else { return State(resume: listening.resumePoint?.verse) }
        return State(isPlaying: listening.isPlaying, chapter: listening.currentVerse?.chapterRef)
    }

    private func observe() {
        guard let listening = model?.listening else { return }
        if #available(iOS 26.0, *) {
            let states = Observations { Self.state(of: listening) }
            observeTask = Task { [weak self] in
                var previous: State?
                for await state in states where state != previous {
                    guard let self, !self.closed else { return }
                    previous = state
                    self.apply(state)
                }
            }
        } else {
            // iOS 17 and 18 have no `Observations`: ask again after every change, as
            // ListeningRuntime does.
            observeTask = Task { [weak self] in self?.track() }
        }
    }

    /// Before iOS 26: reads the state, acts on it, and asks to be told of the next change.
    private func track() {
        guard !closed, let listening = model?.listening else { return }
        let state = withObservationTracking {
            Self.state(of: listening)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.track() }
        }
        guard state != shown else { return }
        shown = state
        apply(state)
    }

    private func apply(_ state: State) {
        root.updateSections(rootSections(state))
        for (chapter, item) in chapterItems {
            item.isPlaying = state.isPlaying && chapter == state.chapter
        }
    }

    // MARK: Root

    func rootSections(_ state: State? = nil) -> [CPListSection] {
        guard let model else { return [] }
        let state = state ?? Self.state(of: model.listening)
        var sections: [CPListSection] = []
        if let resume = resumeItem(state) {
            sections.append(CPListSection(items: [resume]))
        }
        let old = model.store.oldTestament, new = model.store.newTestament
        let oldTitle = String(localized: "Old Testament"), newTitle = String(localized: "New Testament")
        if old.count + new.count + sections.count <= Self.rowLimit {
            sections.append(CPListSection(items: old.map { bookItem($0, state) }, header: oldTitle, sectionIndexTitle: nil))
            sections.append(CPListSection(items: new.map { bookItem($0, state) }, header: newTitle, sectionIndexTitle: nil))
        } else {
            // A car that lists fewer rows than the Bible has books: one row per testament.
            sections.append(CPListSection(items: [
                testamentItem(oldTitle, books: old, state),
                testamentItem(newTitle, books: new, state),
            ]))
        }
        return sections
    }

    /// "Continue listening" and where it goes on: the chapter being heard, or the verse listening stopped at.
    private func resumeItem(_ state: State) -> CPListItem? {
        guard let model else { return nil }
        let detail: String
        if let chapter = state.chapter {
            detail = model.store.format(chapter)
        } else if let verse = state.resume {
            // Said as words, not "23:4", which the car's voice can read as a time.
            detail = model.spoken(verse)
        } else {
            return nil
        }
        let item = CPListItem(text: String(localized: "Continue listening"), detailText: detail,
                              image: UIImage(systemName: "play.fill"))
        item.isPlaying = state.isPlaying
        item.handler = { [weak self] _, completion in
            self?.resume()
            completion()
        }
        return item
    }

    private func testamentItem(_ title: String, books: [BookInfo], _ state: State) -> CPListItem {
        let item = CPListItem(text: title, detailText: nil, image: nil, accessoryImage: nil,
                              accessoryType: .disclosureIndicator)
        item.isPlaying = state.isPlaying && books.contains { $0.id == state.chapter?.book }
        item.handler = { [weak self] _, completion in
            guard let self else { return completion() }
            let template = CPListTemplate(title: title, sections: [
                CPListSection(items: books.map { self.bookItem($0, Self.currentState(self.model)) }),
            ])
            self.push(template, then: completion)
        }
        return item
    }

    private static func currentState(_ model: AppModel?) -> State {
        model.map { state(of: $0.listening) } ?? State()
    }

    private func bookItem(_ book: BookInfo, _ state: State) -> CPListItem {
        let hasTiming = model?.listening.timing.hasTiming(book.id) ?? false
        // A downloadable narration not on the phone yet is greyed like a book with no recording;
        // the download is started in the app, never from the car.
        let downloaded = model?.narration.isOnDevice(book.id) ?? false
        let recorded = hasTiming && downloaded
        let detail: String? = recorded ? nil
            : hasTiming ? String(localized: "Download the narration in the app.")
            : String(localized: "This book has no recording.")
        let item = CPListItem(text: book.name,
                              detailText: detail,
                              image: nil, accessoryImage: nil, accessoryType: .disclosureIndicator)
        item.isEnabled = recorded
        item.isPlaying = state.isPlaying && state.chapter?.book == book.id
        item.handler = { [weak self] _, completion in
            guard let self, recorded else { return completion() }
            self.openBook(book, then: completion)
        }
        return item
    }

    /// The most rows the car lists in one template, across its sections. Varies by car.
    static var rowLimit: Int {
        #if DEBUG
        // `-genevaCarPlayRowLimit 40`: as a car that lists 40 rows, for the fallbacks.
        let forced = UserDefaults.standard.integer(forKey: "genevaCarPlayRowLimit")
        if forced > 0 { return forced }
        #endif
        return max(Int(CPListTemplate.maximumItemCount), 1)
    }

    // MARK: Chapters

    func openBook(_ book: BookInfo, then completion: @escaping () -> Void) {
        guard let model else { return completion() }
        let timing = model.listening.timing
        Task { [weak self] in
            // A book's timing file can be large (Psalms); read it off the main actor before
            // `canListen` asks about its chapters.
            await Task.detached(priority: .userInitiated) { timing.preload(book.id) }.value
            guard let self, !self.closed else { return completion() }
            let chapters = Array(1...max(book.chapterCount, 1))
            let limit = Self.rowLimit
            if chapters.count <= limit {
                self.push(self.chapterTemplate(book, chapters: chapters), then: completion)
            } else {
                // More chapters than the car lists (Psalms has 150): one row per run of them.
                let runs = stride(from: 0, to: chapters.count, by: limit).map {
                    Array(chapters[$0..<min($0 + limit, chapters.count)])
                }
                let rows = runs.prefix(limit).map { run in self.runItem(book, chapters: run) }
                self.push(CPListTemplate(title: book.name, sections: [CPListSection(items: Array(rows))]),
                          then: completion)
            }
        }
    }

    /// "Psalm 1–100": opens that run of chapters.
    private func runItem(_ book: BookInfo, chapters: [Int]) -> CPListItem {
        let first = chapters.first ?? 1, last = chapters.last ?? first
        let title = (model?.store.format(ChapterRef(book: book.id, chapter: first)) ?? book.name) + "–\(last)"
        let item = CPListItem(text: title, detailText: nil, image: nil, accessoryImage: nil,
                              accessoryType: .disclosureIndicator)
        let state = Self.currentState(model)
        item.isPlaying = state.isPlaying && state.chapter.map { $0.book == book.id && chapters.contains($0.chapter) } == true
        item.handler = { [weak self] _, completion in
            guard let self else { return completion() }
            self.push(self.chapterTemplate(book, chapters: chapters, title: title), then: completion)
        }
        return item
    }

    func chapterTemplate(_ book: BookInfo, chapters: [Int], title: String? = nil) -> CPListTemplate {
        let state = Self.currentState(model)
        let items = chapters.map { n -> CPListItem in
            let ref = ChapterRef(book: book.id, chapter: n)
            let item = chapterItem(ref)
            item.isPlaying = state.isPlaying && state.chapter == ref
            return item
        }
        return CPListTemplate(title: title ?? book.name, sections: [CPListSection(items: items)])
    }

    private func chapterItem(_ ref: ChapterRef) -> CPListItem {
        guard let model else { return CPListItem(text: ref.description, detailText: nil) }
        let first = model.store.firstVerse(of: ref)
        let playable = model.listening.canListen(at: first)
        let item = CPListItem(text: model.store.format(ref), detailText: nil)
        item.isEnabled = playable
        item.playingIndicatorLocation = .trailing
        item.handler = { [weak self] _, completion in
            if playable { self?.listen(to: ref) }
            completion()
        }
        chapterItems[ref] = item
        return item
    }

    // MARK: Listening

    func listen(to chapter: ChapterRef) {
        guard let model else { return }
        let listening = model.listening
        // The chapter already playing carries on; any other starts at its first verse.
        if listening.isActive, listening.currentVerse?.chapterRef == chapter {
            if !listening.isPlaying, !listening.resume() { return showProblem() }
        } else if !listening.start(at: model.store.firstVerse(of: chapter)) {
            return showProblem()
        }
        showNowPlaying()
    }

    private func resume() {
        guard let model else { return }
        let listening = model.listening
        if !(listening.isActive && listening.isPlaying) {
            guard listening.resume() else { return showProblem() }
        }
        showNowPlaying()
    }

    private func showNowPlaying() {
        guard let interface else { return }
        let nowPlaying = CPNowPlayingTemplate.shared
        if interface.topTemplate === nowPlaying { return }
        if interface.templates.contains(where: { $0 === nowPlaying }) {
            interface.pop(to: nowPlaying, animated: true, completion: nil)
        } else {
            interface.pushTemplate(nowPlaying, animated: true, completion: nil)
        }
    }

    private func showProblem() {
        guard let interface else { return }
        let message = model?.listening.problem?.message ?? String(localized: "Listening could not start here.")
        log.notice("CarPlay could not start listening: \(message, privacy: .public)")
        let alert = CPAlertTemplate(titleVariants: [message], actions: [
            CPAlertAction(title: String(localized: "OK"), style: .cancel) { [weak interface] _ in
                interface?.dismissTemplate(animated: true, completion: nil)
            },
        ])
        interface.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: Navigation

    #if DEBUG
    /// The DEBUG check reads what would have been pushed, since it has no car to push to.
    var debugPushed: ((CPTemplate) -> Void)?
    #endif

    private func push(_ template: CPTemplate, then completion: @escaping () -> Void) {
        #if DEBUG
        debugPushed?(template)
        #endif
        guard let interface, !closed else { return completion() }
        interface.pushTemplate(template, animated: true) { _, _ in completion() }
    }
}
