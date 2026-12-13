import Foundation
import Observation

/// The one object the reader and the controls share.
@MainActor @Observable
public final class AppModel {
    public let store: BibleStore
    public let parser: ReferenceParser
    public let search: BibleSearch
    /// Listening (read-along). Attach the audio output with `listening.attach(_:)`.
    public let listening: ListeningModel
    /// The narration download (docs/NARRATION_DOWNLOAD.md). The app calls `narration.configure`
    /// at launch; until then it counts the narration as inside the app.
    public let narration: Narration
    /// nil: nothing is saved (previews).
    public let saveDirectory: URL?

    /// Saved whenever it changes. The reader re-typesets when `settings.layoutKey` changes.
    public var settings: ReaderSettings {
        didSet {
            guard settings != oldValue, let saveDirectory else { return }
            persist { try settings.save(to: saveDirectory) }
        }
    }

    public private(set) var library: SavedLibrary

    /// The verse at the top of the page being read.
    public private(set) var position: VerseRef
    /// How far into `position` that page begins (0...1); 0 after a jump.
    @ObservationIgnored public private(set) var positionFraction: Double = 0
    /// Bumped by every jump (`go(to:)`, `goBack()`); the reader observes it and shows `position`.
    public private(set) var jumpToken = 0
    public private(set) var backStack: [VerseRef] = []
    public var canGoBack: Bool { !backStack.isEmpty }

    /// Controls and status bar shown. Cannot become false while `keepsChromeVisible` is set, so
    /// no caller (a tap on the page, a page turn) has to know about it.
    public var chromeVisible: Bool {
        get { chromeShown }
        set {
            let shown = newValue || keepsChromeVisible
            if shown != chromeShown { chromeShown = shown }
        }
    }
    /// Set while the controls must stay on screen: with VoiceOver or Switch Control there is no
    /// tap on the middle of the page to bring them back. Setting it shows the controls; clearing
    /// it leaves them showing until they are next hidden in the ordinary way.
    public var keepsChromeVisible = false {
        didSet { if keepsChromeVisible, !chromeShown { chromeShown = true } }
    }
    /// Storage for `chromeVisible`, which is the only thing that writes it besides the rule above.
    private var chromeShown = false
    /// The verse long-pressed, or nil.
    public var selection: VerseRef?
    /// The verse whose notes should be shown, or nil.
    public var notesRequest: VerseRef?
    /// Bumped whenever something drawn on the typeset page changes (highlights, a personal
    /// note's margin mark appearing or going).
    public private(set) var contentRevision = 0
    /// The last save failure, for diagnostics; nil when saving works.
    public private(set) var lastSaveError: String?
    /// Bumped at a calm moment at which the rating prompt may be asked for: a chapter read to
    /// its end by a page turn with nothing playing, or a listening session closed. The app
    /// observes it, asks, and reports back with `ratingWasAsked()`. See "Rating prompt" below.
    public private(set) var ratingMoment = 0

    /// Called after the reader changes a bookmark, highlight or note (not after a merge from
    /// iCloud). The iCloud copy is written from here.
    @ObservationIgnored public var onLibraryChange: (() -> Void)?

    /// The bundled reading plans, in the order to offer them; empty for an edition without them.
    public let readingPlans: [ReadingPlan]
    /// The plans followed and what is ticked in them, saved in `plan-progress.json`.
    public private(set) var planProgress: PlanProgress
    /// Called after the plans followed or their ticks change, here or by a merge from iCloud
    /// (the app reschedules reminders).
    @ObservationIgnored public var onPlansChange: (() -> Void)?
    /// Called after a change made on this device (not after a merge from iCloud). The iCloud
    /// copy of the plans is written from here.
    @ObservationIgnored public var onPlanProgressChange: (() -> Void)?
    /// The bundled glossary of old words, or nil (every edition but the 1599 English).
    public let glossary: Glossary?

    /// The pending debounced save of the place (`schedulePositionSave`), readable so tests can
    /// wait for it instead of sleeping.
    @ObservationIgnored private(set) var positionSaveTask: Task<Void, Never>?
    /// The debounce before a page turn is saved: 400 ms. Tests replace it with a gate they open.
    @ObservationIgnored var positionSaveDelay: @Sendable () async -> Void = {
        try? await Task.sleep(for: .milliseconds(400))
    }
    /// The library as last written, so a position save does not rewrite an unchanged library.
    @ObservationIgnored private var savedLibrary: SavedLibrary?
    static let backStackLimit = 50

    /// The app's version ("1.0.2"): the rating prompt is asked for once in each.
    public let appVersion: String
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var ratingGate = RatingGate()
    /// When the chapter of `position` was opened, to tell reading from leafing through.
    @ObservationIgnored private var chapterOpened: Date

    // MARK: Init

    /// The app's initialiser: bundled data directory and a save directory (Application Support).
    public convenience init(dataDirectory: URL, saveDirectory: URL, appVersion: String = "") throws {
        self.init(store: try BibleStore(directory: dataDirectory), saveDirectory: saveDirectory,
                  appVersion: appVersion, plans: ReadingPlanCatalog.load(from: dataDirectory),
                  glossary: Glossary.load(from: dataDirectory))
    }

    /// Any store (a test fixture or in-memory) and an optional save directory.
    public init(store: BibleStore, saveDirectory: URL?, timing: TimingStore? = nil,
                now: @escaping () -> Date = Date.init, appVersion: String = "",
                plans: ReadingPlanCatalog? = nil, glossary: Glossary? = nil) {
        self.store = store
        self.glossary = glossary
        // A plan this version cannot name keeps its place after the known ones.
        let known = ReadingPlan.known
        readingPlans = (plans?.plans ?? []).enumerated().sorted { a, b in
            (known.firstIndex(of: a.element.id) ?? known.count + a.offset, a.offset)
                < (known.firstIndex(of: b.element.id) ?? known.count + b.offset, b.offset)
        }.map(\.element)
        self.appVersion = appVersion
        self.now = now
        chapterOpened = now()
        let timing = timing ?? TimingStore(store: store)
        self.parser = ReferenceParser(store: store)
        self.search = BibleSearch(store: store)
        self.saveDirectory = saveDirectory
        let recorded = store.books.map(\.id).filter(timing.hasTiming)
        let sizes = store.directory.flatMap(NarrationSizes.load(from:))
        if let saveDirectory {
            // Every earlier version saved a reading state and carried the narration inside the
            // app, so a state found before this launch means an update from one of them.
            let older = FileManager.default.fileExists(atPath: saveDirectory.appendingPathComponent(ReadingState.fileName).path)
            narration = Narration(books: recorded, sizes: sizes, saveDirectory: saveDirectory, foundOlderState: older)
            settings = ReaderSettings.load(from: saveDirectory)
            library = SavedLibrary.load(from: saveDirectory)
            let state = ReadingState.load(from: saveDirectory)
            let start = state.position.flatMap { store.book($0.book) != nil ? store.resolve($0) : nil }
            position = start ?? store.firstChapter.map(store.firstVerse(of:)) ?? VerseRef(book: "GEN", chapter: 1, verse: 1)
            if let start, start == state.position, let fraction = state.positionFraction {
                positionFraction = min(max(fraction, 0), 1)
            }
            backStack = state.backStack.filter { store.book($0.book) != nil }
            let resume = state.listening.flatMap { store.book($0.verse.book) != nil ? $0 : nil }
            listening = ListeningModel(store: store, timing: timing, resumeFrom: resume, now: now)
            planProgress = PlanProgress.load(from: saveDirectory)
            savedLibrary = library
            if let record = state.rating { ratingGate = RatingGate(record: record) }
        } else {
            narration = Narration(books: recorded, sizes: sizes, saveDirectory: nil)
            planProgress = PlanProgress()
            settings = ReaderSettings()
            library = SavedLibrary()
            position = store.firstChapter.map(store.firstVerse(of:)) ?? VerseRef(book: "GEN", chapter: 1, verse: 1)
            listening = ListeningModel(store: store, timing: timing, now: now)
        }
        listening.onSaveRequest = { [weak self] in self?.saveNow() }
        listening.onNotDownloaded = { [weak self] _ in self?.narration.offer() }
        listening.bookOnDevice = { [weak self] book in self?.narration.isOnDevice(book) ?? true }
        listening.onChapterHeard = { [weak self] in self?.chapterHeard($0) }
        listening.onQueueEntryHeard = { [weak self] in self?.queueEntryHeard($0) }
        listening.onSessionEnded = { [weak self] in self?.offerRatingMoment() }
    }

    /// For SwiftUI previews: the app bundle's data if present, else a few built-in verses.
    /// Saves nothing.
    public static func preview() -> AppModel {
        if let dir = Bundle.main.resourceURL, let store = try? BibleStore(directory: dir) {
            return AppModel(store: store, saveDirectory: nil)
        }
        return AppModel(store: .sample, saveDirectory: nil)
    }

    // MARK: Reading position

    /// The reader calls this on every page turn with the verse at the top of the page and how
    /// far into it the page begins. Hides the controls (a page turn dismisses them) and saves the
    /// place and history shortly after. `hideControls` is true for a turn by hand and false for
    /// one made by following the voice.
    public func readerDidShow(_ ref: VerseRef, fraction: Double = 0, hideControls: Bool = true) {
        if hideControls { chromeVisible = false }
        let fraction = min(max(fraction, 0), 1)
        guard ref != position || fraction != positionFraction else { return }
        let left = position.chapterRef
        // Forward within a chapter: the verses before the new page's top verse were read (or,
        // following the voice, heard). A plan portion ending there is finished.
        // While a plan's day is read aloud the queue ticks what is heard (`queueEntryHeard`).
        if ref.chapterRef == left, ref.verse > position.verse, hideControls || listening.queue == nil,
           !hideControls || now().timeIntervalSince(chapterOpened) >= RatingGate.minimumReadingSeconds {
            planChapterFinished(left, throughVerse: ref.verse - 1)
        }
        if ref.chapterRef != left { library.recordVisit(ref) }
        if ref != position { position = ref }
        positionFraction = fraction
        schedulePositionSave()
        if ref.chapterRef != left { chapterChanged(from: left, byHand: hideControls) }
    }

    /// Jump from the controls. Pushes the old place on the back stack.
    public func go(to ref: VerseRef) {
        let target = store.resolve(ref)
        if target != position {
            backStack.append(position)
            if backStack.count > Self.backStackLimit { backStack.removeFirst(backStack.count - Self.backStackLimit) }
        }
        if target.chapterRef != position.chapterRef { chapterOpened = now() }
        position = target
        positionFraction = 0
        library.recordVisit(target)
        jumpToken &+= 1
        selection = nil
        saveNow()
    }

    public func go(to chapter: ChapterRef) { go(to: store.firstVerse(of: chapter)) }
    public func go(to parsed: ParsedReference) { go(to: parsed.target) }

    public func goBack() {
        guard let previous = backStack.popLast() else { return }
        if previous.chapterRef != position.chapterRef { chapterOpened = now() }
        position = previous
        positionFraction = 0
        jumpToken &+= 1
        selection = nil
        saveNow()
    }

    /// Writes everything pending now. Call when the scene leaves the foreground.
    public func saveNow() {
        positionSaveTask?.cancel()
        positionSaveTask = nil
        guard let saveDirectory else { return }
        let rating = ratingGate.record
        let state = ReadingState(position: position, positionFraction: positionFraction, backStack: backStack,
                                 listening: listening.savedPosition,
                                 rating: rating == RatingRecord() ? nil : rating)
        let library = library
        let libraryChanged = library != savedLibrary
        // Two files, two tries: one that cannot be written must not stop the other being saved.
        var failures: [String] = []
        do { try state.save(to: saveDirectory) } catch { failures.append("\(error)") }
        if libraryChanged {
            do {
                try library.save(to: saveDirectory)
                savedLibrary = library
            } catch { failures.append("\(error)") }
        }
        lastSaveError = failures.isEmpty ? nil : failures.joined(separator: "; ")
    }

    private func schedulePositionSave() {
        guard saveDirectory != nil else { return }
        positionSaveTask?.cancel()
        let delay = positionSaveDelay
        positionSaveTask = Task { [weak self] in
            await delay()
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveLibrary(notify: Bool = true) {
        defer { if notify { onLibraryChange?() } }
        guard let saveDirectory else { return }
        let library = library
        persist { try library.save(to: saveDirectory) }
        if lastSaveError == nil { savedLibrary = library }
    }

    /// Folds the copy kept in the reader's iCloud into the library (see `SavedLibrary.merge`),
    /// saves the result on this device and redraws the page. Returns true when anything changed.
    @discardableResult
    public func mergeFromCloud(_ remote: SyncedLibrary) -> Bool {
        guard library.merge(remote) else { return false }
        contentRevision &+= 1
        saveLibrary(notify: false)
        return true
    }

    private func persist(_ work: () throws -> Void) {
        do {
            try work()
            lastSaveError = nil
        } catch {
            lastSaveError = "\(error)"
        }
    }

    // MARK: Rating prompt

    // `RatingGate` holds the rule (never in the first visit, three chapters finished, once for
    // a version). This section feeds it and names the calm moments. The app asks with the
    // system's own prompt and nothing else; what the gate remembers is saved with the reading
    // place, on this device only.

    /// The app came to the front: at launch and on every return from the background. An app
    /// that never calls this (a preview, a scripted debug launch) counts nothing and never asks.
    public func appCameToFront() {
        let firstUse = ratingGate.record.firstUse
        ratingGate.cameToFront(at: now())
        if ratingGate.record.firstUse != firstUse { saveNow() }
    }

    /// The app went to the background. Call before `saveNow()`.
    public func appWentAway() {
        ratingGate.wentAway(at: now())
    }

    /// Whether the rating prompt may be asked for at this instant: the gate allows it and
    /// nothing is being read aloud or shown over the page by the model. The app adds what only
    /// it knows (a control's sheet, the first-run hint, the scene not being active).
    public var canAskForRatingNow: Bool {
        !listening.isPlaying && selection == nil && notesRequest == nil
            && ratingGate.mayAsk(version: appVersion, now: now(), calendar: .current)
    }

    /// The app asked the system for its rating prompt. This version does not ask again.
    public func ratingWasAsked() {
        ratingGate.asked(version: appVersion, at: now())
        saveNow()
    }

    /// The chapters finished towards the next ask, for tests and diagnostics.
    public var chaptersFinishedForRating: [ChapterRef] { ratingGate.record.finished }

    private func offerRatingMoment() {
        if canAskForRatingNow { ratingMoment &+= 1 }
    }

    /// The page now shows another chapter than `left`, by a page turn (not a jump).
    private func chapterChanged(from left: ChapterRef, byHand: Bool) {
        let openFor = now().timeIntervalSince(chapterOpened)
        chapterOpened = now()
        // Forward into the very next chapter, by hand: `left` was read to its end. A turn made
        // by following the voice is counted by the listening side, when the chapter is heard out.
        guard byHand, store.nextChapter(after: left) == position.chapterRef else { return }
        if openFor >= RatingGate.minimumReadingSeconds { planChapterFinished(left) }
        guard ratingGate.chapterRead(left, openFor: openFor) else { return }
        offerRatingMoment()
    }

    private func chapterHeard(_ chapter: ChapterRef) {
        // A plan's day being heard ticks its own parts (`queueEntryHeard`); here only the rating.
        if listening.queue == nil { planChapterFinished(chapter) }
        let before = ratingGate.record
        ratingGate.chapterHeard(chapter)
        if ratingGate.record != before { saveNow() }
    }

    // MARK: Reading plans

    // The rules are `PlanProgress`'s (docs/READING_PLANS.md): readings finished count, never the
    // calendar. This section saves after every change and feeds it the chapters finished, at the
    // same moments the rating prompt counts: a chapter read to its end by a page turn by hand at
    // least 10 seconds after it opened, a chapter heard out, and (for a plan's portion of a
    // chapter) a page turned forward past the portion's last verse.

    /// The time now, from the model's clock (tests set it).
    public var currentDate: Date { now() }

    public func readingPlan(_ id: String) -> ReadingPlan? { readingPlans.first { $0.id == id } }

    /// Where the reader stands in `plan`, or nil when it is not being followed.
    public func planStatus(_ plan: ReadingPlan) -> PlanStatus? { planProgress.status(of: plan) }

    /// The plans being followed, in the order of `readingPlans`.
    public var followedPlans: [PlanStatus] { readingPlans.compactMap(planStatus) }

    /// Begins `plan` at `firstDay` (or again, replacing a run already followed).
    public func startPlan(_ plan: ReadingPlan, firstDay: Int = 1) {
        planProgress.start(plan, firstDay: firstDay, at: now())
        savePlans()
    }

    /// Begins `plan` again from the day its run began, with nothing ticked.
    public func restartPlan(_ plan: ReadingPlan) {
        planProgress.restart(plan, at: now())
        savePlans()
    }

    /// Stops following `plan`; its progress goes.
    public func dropPlan(_ plan: ReadingPlan) {
        planProgress.drop(plan.id, at: now())
        savePlans()
    }

    public func pausePlan(_ plan: ReadingPlan) {
        planProgress.pause(plan.id, at: now())
        savePlans()
    }

    public func resumePlan(_ plan: ReadingPlan) {
        planProgress.resume(plan.id, at: now())
        savePlans()
    }

    /// Ticks or unticks one reading by hand.
    public func setPlanReading(_ done: Bool, plan: ReadingPlan, day: Int, reading: Int) {
        let before = planProgress
        planProgress.setReading(done, plan: plan, day: day, reading: reading, at: now())
        if planProgress != before { savePlans() }
    }

    /// Ticks or unticks a whole day by hand.
    public func setPlanDay(_ done: Bool, plan: ReadingPlan, day: Int) {
        let before = planProgress
        planProgress.setDay(done, plan: plan, day: day, at: now())
        if planProgress != before { savePlans() }
    }

    // MARK: Listening to a plan's day

    /// The plan's day `day` as a queue to listen to, standing on the first part not yet done
    /// (the first part when all are). `title` names it on the lock screen.
    public func listeningQueue(for plan: ReadingPlan, day: Int, title: String) -> ListeningQueue? {
        guard var queue = ListeningQueue(plan: plan, day: day, title: title, store: store) else { return nil }
        if let status = planStatus(plan),
           let open = queue.entries.firstIndex(where: { !status.isDone(day: day, reading: $0.reading, part: $0.partIndex) }) {
            queue.index = open
        }
        return queue
    }

    /// Whether the day can be offered for listening: listening works and the voice reads a book
    /// of the day. Asked as the plan screen draws, so it reads no timing file; whether the audio
    /// files are there is found when `listen(to:day:title:)` starts.
    public func canListen(to plan: ReadingPlan, day: Int) -> Bool {
        guard listening.isAvailable, let parts = plan.day(day)?.parts else { return false }
        return parts.contains { listening.timing.hasTiming($0.book) }
    }

    /// Plays the plan's day: its parts one after another, each ticked as it is heard to its
    /// end, from the first part not yet done, or from where listening to this day last stopped.
    /// Returns false when it cannot play (`listening.problem` says why).
    @discardableResult
    public func listen(to plan: ReadingPlan, day: Int, title: String) -> Bool {
        guard let queue = listeningQueue(for: plan, day: day, title: title) else { return false }
        let saved = listening.savedPosition
        // Carry on where this day was left, if that part is still to finish.
        let resume = saved.flatMap { point -> ListeningPosition? in
            guard point.queue?.plan == plan.id, point.queue?.day == day,
                  let i = queue.entryIndex(of: point.verse), i >= queue.index,
                  let status = planStatus(plan),
                  !status.isDone(day: day, reading: queue.entries[i].reading, part: queue.entries[i].partIndex) else { return nil }
            return point
        }
        return listening.start(queue: queue, from: resume)
    }

    /// The narration of a plan's day played one of its parts to the end: tick it in that plan,
    /// and count it in the other plans followed by their own rule.
    private func queueEntryHeard(_ queue: ListeningQueue) {
        let entry = queue.current
        let before = planProgress
        if let plan = readingPlan(queue.plan) {
            planProgress.partHeard(plan: plan, day: queue.day, reading: entry.reading, part: entry.partIndex,
                                   key: entry.part, at: now())
        }
        if !planProgress.enrollments.isEmpty {
            planProgress.chapterFinished(entry.chapter, throughVerse: entry.wholeChapter ? nil : entry.last.verse,
                                         plans: readingPlans.filter { $0.id != queue.plan }, at: now())
        }
        if planProgress != before { savePlans() }
    }

    private func planChapterFinished(_ chapter: ChapterRef, throughVerse: Int? = nil) {
        guard !planProgress.enrollments.isEmpty else { return }
        let changed = planProgress.chapterFinished(chapter, throughVerse: throughVerse, plans: readingPlans, at: now())
        if !changed.isEmpty { savePlans() }
    }

    private func savePlans(fromCloud: Bool = false) {
        defer {
            onPlansChange?()
            if !fromCloud { onPlanProgressChange?() }
        }
        guard let saveDirectory else { return }
        let progress = planProgress
        persist { try progress.save(to: saveDirectory) }
    }

    /// Folds the copy of the plans kept in the reader's iCloud into this device's (see
    /// `PlanProgress.merge`) and saves the result. Returns true when anything changed.
    @discardableResult
    public func mergePlansFromCloud(_ remote: PlanProgress) -> Bool {
        guard planProgress.merge(remote) else { return false }
        savePlans(fromCloud: true)
        return true
    }

    // MARK: Old words

    /// The glossary entry for a word as printed in `verse`, when the glossary is bundled.
    public func oldWord(_ word: String, in verse: VerseRef) -> GlossaryEntry? {
        glossary?.entry(for: word, in: verse)
    }

    /// Whether the page marks old words: the edition has a glossary and the setting is on.
    public var marksOldWords: Bool { glossary != nil && settings.markOldWords }

    /// The old words of a verse as the page marks them, each once, in the order they come; empty
    /// when the page does not mark them. The verse menu lists them, so a word near the edge of
    /// the page, where a tap turns the page, still has its meaning a long press away.
    public func oldWords(in ref: VerseRef) -> [(word: String, entry: GlossaryEntry)] {
        guard marksOldWords, let verse = store.verse(ref) else { return [] }
        var seen = Set<String>()
        var found: [(word: String, entry: GlossaryEntry)] = []
        for piece in text(for: verse).split(separator: " ") {
            let word = piece.trimmingCharacters(in: CharacterSet.letters.inverted)
            guard word.count > 1, let entry = oldWord(word, in: ref), seen.insert(entry.id).inserted else { continue }
            found.append((word, entry))
        }
        return found
    }

    // MARK: Text

    /// The verse text in the spelling the settings ask for.
    public func text(for verse: Verse) -> String { verse.text(modernLetters: settings.modernLetters) }

    public func chapter(_ ref: ChapterRef) -> Chapter? { store.chapter(ref) }
    public func notes(for chapter: ChapterRef) -> [Int: [Note]] { store.notes(for: chapter) }
    public func notes(for ref: VerseRef) -> [Note] { store.notes(for: ref) }

    /// "Genesis 1:3" / "Gen 1:3".
    public func format(_ ref: VerseRef, style: ReferenceStyle = .full) -> String { store.format(ref, style: style) }
    /// "Genesis 1" / "Psalm 23".
    public func format(_ chapter: ChapterRef, style: ReferenceStyle = .full) -> String { store.format(chapter, style: style) }

    /// Text for Copy and Share: the verse in quotes, then its reference.
    public func citation(for ref: VerseRef) -> String {
        guard let verse = store.verse(ref) else { return format(ref) }
        return "\u{201C}\(text(for: verse))\u{201D}\n\(format(ref)) (\(store.edition(for: ref.chapterRef)))"
    }

    /// Typed text as a reference, or nil (then search for it as words).
    public func parseReference(_ text: String) -> ParsedReference? { parser.parse(text) }

    // MARK: Highlights and bookmarks

    public func highlights(in chapter: ChapterRef) -> [Int: HighlightColor] { library.highlights(in: chapter) }
    public func highlightColor(for ref: VerseRef) -> HighlightColor? { library.highlightColor(for: ref) }

    public func highlight(_ ref: VerseRef, color: HighlightColor) {
        guard library.highlightColor(for: ref) != color else { return }
        library.setHighlight(color, for: ref)
        contentRevision &+= 1
        saveLibrary()
    }

    public func removeHighlight(_ ref: VerseRef) {
        guard library.highlightColor(for: ref) != nil else { return }
        library.removeHighlight(ref)
        contentRevision &+= 1
        saveLibrary()
    }

    public func isBookmarked(_ ref: VerseRef) -> Bool { library.isBookmarked(ref) }

    public func addBookmark(_ ref: VerseRef) {
        guard !library.isBookmarked(ref) else { return }
        library.addBookmark(ref)
        saveLibrary()
    }

    public func removeBookmark(_ ref: VerseRef) {
        guard library.isBookmarked(ref) else { return }
        library.removeBookmark(ref)
        saveLibrary()
    }

    public func toggleBookmark(_ ref: VerseRef) {
        isBookmarked(ref) ? removeBookmark(ref) : addBookmark(ref)
    }

    public func clearHistory() {
        library.clearHistory()
        saveLibrary()
    }

    // MARK: My notes (personal, not the Geneva notes)

    public func note(for ref: VerseRef) -> PersonalNote? { library.note(for: ref) }

    /// Saves the note as typed. Empty or whitespace-only text deletes it. Bumps
    /// `contentRevision` only when the verse gains or loses its margin mark, so saving on every
    /// keystroke does not re-typeset the page.
    public func setNote(_ text: String, for ref: VerseRef) {
        let had = library.note(for: ref) != nil
        let before = library.notes
        library.setNote(text, for: ref)
        guard library.notes != before else { return }
        if had != (library.note(for: ref) != nil) { contentRevision &+= 1 }
        saveLibrary()
    }

    public func deleteNote(_ ref: VerseRef) { setNote("", for: ref) }

    public func myNotes(order: NoteOrder = .newestFirst) -> [PersonalNote] { library.notes(order: order) }

    /// Notes whose text contains `query` (case-insensitive). Empty query: all notes.
    public func searchMyNotes(_ query: String, order: NoteOrder = .newestFirst) -> [PersonalNote] {
        library.searchNotes(query, order: order)
    }

    /// Verse numbers in a chapter that carry a personal note (the reader draws a margin mark).
    public func notedVerses(in chapter: ChapterRef) -> Set<Int> { library.notedVerses(in: chapter) }

    /// All notes as plain text for Share: for each, the reference, the verse in quotes, then
    /// the note, separated by blank lines.
    public func myNotesExport(order: NoteOrder = .bibleOrder) -> String {
        let entries = library.notes(order: order).map { note -> String in
            var lines = [format(note.ref)]
            if let verse = store.verse(note.ref) { lines.append("\u{201C}\(text(for: verse))\u{201D}") }
            lines.append(note.text)
            return lines.joined(separator: "\n")
        }
        return ([String(format: phrase("My notes, %@"), store.edition)] + entries).joined(separator: "\n\n") + "\n"
    }
}

extension BibleStore {
    /// A tiny in-memory Bible (Genesis 1:1-5, Psalm 23:1-2, John 3:16-17) for previews.
    public static var sample: BibleStore {
        let books = [
            BookInfo(id: "GEN", ordinal: 1, name: "Genesis", longName: "The First Book of Moses, called Genesis",
                     abbrev: "Gen", testament: .old, verseCounts: [5]),
            BookInfo(id: "PSA", ordinal: 19, name: "Psalms", longName: "The Book of Psalms",
                     abbrev: "Psa", testament: .old, verseCounts: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                                                                   0, 0, 0, 0, 0, 0, 0, 2]),
            BookInfo(id: "JHN", ordinal: 43, name: "John", longName: "THE GOSPEL ACCORDING TO ST. JOHN",
                     abbrev: "Jhn", testament: .new, verseCounts: [0, 0, 2]),
        ]
        let gen = BookText(id: "GEN", chapters: [Chapter(n: 1, verses: [
            Verse(n: 1, original: "In the beginning God created the heauen and the earth.",
                  modern: "In the beginning God created the heaven and the earth."),
            Verse(n: 2, original: "And the earth was without forme and voide, and darkenesse was vpon the deepe, and the Spirit of God moued vpon the waters.",
                  modern: "And the earth was without forme and voide, and darkenesse was upon the deepe, and the Spirit of God moved upon the waters."),
            Verse(n: 3, original: "Then God said, Let there be light: And there was light."),
            Verse(n: 4, original: "And God sawe the light that it was good, and God separated the light from the darkenes."),
            Verse(n: 5, original: "And God called the light, Day, and the darkenes, he called Night. So the euening and the morning were the first day.",
                  modern: "And God called the light, Day, and the darkenes, he called Night. So the evening and the morning were the first day."),
        ])])
        let psa = BookText(id: "PSA", chapters: (1...23).map { n in
            Chapter(n: n, verses: n == 23 ? [
                Verse(n: 1, original: "The Lord is my shepheard, I shall not want."),
                Verse(n: 2, original: "He maketh me to rest in greene pasture, and leadeth me by the still waters."),
            ] : [])
        })
        let jhn = BookText(id: "JHN", chapters: (1...3).map { n in
            Chapter(n: n, verses: n == 3 ? [
                Verse(n: 16, original: "For God so loued the worlde, that hee hath giuen his onely begotten Sonne, that whosoeuer beleeueth in him, should not perish, but haue euerlasting life.",
                      modern: "For God so loved the worlde, that hee hath given his onely begotten Sonne, that whosoever beleeveth in him, should not perish, but have everlasting life."),
                Verse(n: 17, original: "For God sent not his Sonne into the world, to condemne the worlde, but that the world through him might be saued.",
                      modern: "For God sent not his Sonne into the world, to condemne the worlde, but that the world through him might be saved."),
            ] : [])
        })
        let notes = BookNotes(id: "GEN", argument: nil, chapters: ["1": ["1": [
            Note(key: "a", anchor: "beginning", wordIndex: 2,
                 text: "First of all, and before any creature was, God made heaven and earth out of nothing."),
        ]]])
        return BibleStore(index: BibleIndex(edition: "Geneva Bible, 1599", source: "preview sample", books: books),
                          texts: [gen, psa, jhn], notes: [notes])
    }
}
