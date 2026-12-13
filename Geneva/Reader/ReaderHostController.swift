import GenevaCore
import Observation
import UIKit

/// The values from the model and environment that the reader reacts to.
struct ReaderInputs: Equatable {
    var settings: ReaderSettings
    var jumpToken: Int
    var contentRevision: Int
    var selection: VerseRef?
    var reduceMotion: Bool
    var chromeVisible: Bool
    /// Room to keep clear for the controls' bars at the top and bottom of the safe area. Zero
    /// unless the controls are held on screen (VoiceOver, Switch Control); then the page is set
    /// between the bars instead of under them.
    var chromeTop: CGFloat = 0
    var chromeBottom: CGFloat = 0
}

/// Hosts a scroll-style UIPageViewController over the page stream, and owns every rule about
/// keeping the place across re-layouts.
final class ReaderHostController: UIViewController, UIPageViewControllerDataSource,
    UIPageViewControllerDelegate, ReaderPageActions, UIPopoverPresentationControllerDelegate {

    private struct ConfigKey: Equatable {
        var style: String
        var geometry: ReaderGeometry
        var revision: Int
        var openLayout: OpenLayout
    }

    private let model: AppModel
    /// Opens the note editor; RootView owns the sheet and hands this down through ReaderView.
    var openMyNote = OpenMyNoteAction()
    /// Where the player bar goes and where Play starts; RootView owns it.
    var report: ReaderReport? {
        didSet {
            guard report !== oldValue else { return }
            report?.firstWordOnPage = { [weak self] in self?.firstWordOnPage() }
            if let report, let frame = laidOutBarFrame { report.setBarFrame(frame) }
        }
    }
    private var laidOutBarFrame: CGRect?
    private let engine: ReaderLayoutEngine
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                             options: [.interPageSpacing: 0])
    private var inputs: ReaderInputs?
    private var configKey: ConfigKey?
    private var style: ReaderStyle?
    private var geometry: ReaderGeometry?
    private var lastJumpToken: Int?
    private var pendingFlash: VerseRef?
    private var isTurning = false {
        didSet { if isTurning { turnStarted = .now } }
    }
    private var turnStarted = ContinuousClock.now
    /// A re-layout asked for while a page was sliding waits for the turn to end (nil: none;
    /// true: it is a jump). Re-setting the pager mid-slide would lose the turn.
    private var deferredRebuild: Bool?
    private var swipes: [UISwipeGestureRecognizer] = []
    private var prefetchTask: Task<Void, Never>?
    private var laidOutInsets: (size: CGSize, insets: UIEdgeInsets)?
    /// The spoken verse and word, shared with every live page.
    private let marks = ReadAlongMarks()
    /// The page area keeps a band free for the player bar while a listening session is open.
    private var barReserved = false
    private var lastFollowToken: Int?
    /// The chapter the voice was last heard in, for VoiceOver's "next chapter" announcement.
    private var heardChapter: ChapterRef?
    /// Set while a rotor moves the page: the rotor hands VoiceOver the element itself, so the
    /// rebuild must not post a focus change of its own.
    private var rotorMoving = false

    private var current: SpreadViewController? { pager.viewControllers?.first as? SpreadViewController }
    private var reduceMotion: Bool { inputs?.reduceMotion ?? UIAccessibility.isReduceMotionEnabled }
    /// A slide that never reported its end (should not happen) stops blocking after 2 s, but
    /// never while the person still has a page under their finger.
    private var turnInProgress: Bool {
        isTurning && (ContinuousClock.now - turnStarted < .seconds(2) || pagerIsDragging)
    }
    private var pagerIsDragging: Bool {
        guard let scroll = pager.view.subviews.lazy.compactMap({ $0 as? UIScrollView }).first else { return false }
        return scroll.isTracking || scroll.isDragging || scroll.isDecelerating
    }
    /// A spread of two text pages turns two pages; everything else turns one.
    private var step: Int {
        (geometry?.isSpread ?? false) && openLayout == .twoPages ? 2 : 1
    }
    /// What the right-hand page of a spread shows. A saved "Geneva notes" choice has nothing to
    /// show in a copy without the notes, so there it is always the next page.
    private var openLayout: OpenLayout? {
        guard let inputs else { return nil }
        return model.store.hasNotes ? inputs.settings.openLayout : .twoPages
    }

    init(model: AppModel) {
        self.model = model
        engine = ReaderLayoutEngine(model: model)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        let root = ReaderHostView()
        root.host = self
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = (inputs?.settings.theme ?? .night).palette.background.uiColor
        view.isAccessibilityElement = false

        addChild(pager)
        pager.view.frame = view.bounds
        pager.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pager.view.backgroundColor = .clear
        view.addSubview(pager.view)
        pager.didMove(toParent: self)
        pager.dataSource = self
        pager.delegate = self

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.45
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(press)
        // Under Reduce Motion the pager's own sliding swipe is off and these turn with a crossfade.
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = direction
            swipe.isEnabled = false
            view.addGestureRecognizer(swipe)
            swipes.append(swipe)
        }
        updateSwipeMode()

        barReserved = model.listening.isActive
        lastFollowToken = model.listening.followToken
        heardChapter = model.listening.currentVerse?.chapterRef
        observeListening()
        view.accessibilityCustomRotors = makeRotors()

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self,
                                 UITraitAccessibilityContrast.self, UITraitDisplayScale.self]) {
            (controller: ReaderHostController, _: UITraitCollection) in
            controller.view.setNeedsLayout()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Re-paginate before the pager lays out, so the first frame at a new size is already right.
        rebuildIfNeeded()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    // MARK: Inputs from SwiftUI

    func apply(_ new: ReaderInputs) {
        let old = inputs
        inputs = new
        view.backgroundColor = new.settings.theme.palette.background.uiColor

        var forceTarget = false
        if let lastJumpToken, lastJumpToken != new.jumpToken {
            forceTarget = true
            pendingFlash = model.position
        }
        lastJumpToken = new.jumpToken
        if old?.reduceMotion != new.reduceMotion { updateSwipeMode() }

        if old?.settings != new.settings || old?.contentRevision != new.contentRevision || forceTarget
            || old?.chromeTop != new.chromeTop || old?.chromeBottom != new.chromeBottom {
            rebuildIfNeeded(forceTarget: forceTarget)
        }
        if forceTarget { stopFollowingIfJumpedAway() }
        if old?.selection != new.selection {
            current?.setSelection(new.selection)
            if let closed = old?.selection, new.selection == nil { returnVoiceOver(to: closed) }
        }
    }

    /// The verse menu closed: VoiceOver goes back to its verse. The element it came from may be
    /// gone (a highlight redraws the page), so it is found again on the page now showing, once
    /// the sheet has gone. Not while another sheet took its place (my note, Geneva notes).
    private func returnVoiceOver(to verse: VerseRef) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, view.window?.rootViewController?.presentedViewController == nil,
                  model.selection == nil, let element = current?.verseElement(for: verse) else { return }
            UIAccessibility.post(notification: .layoutChanged, argument: element)
        }
    }

    // MARK: Layout and place keeping

    private func rebuildIfNeeded(forceTarget: Bool = false) {
        guard let inputs, isViewLoaded, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let style = ReaderStyle(settings: inputs.settings, traits: traitCollection)
        var insets = readingInsets()
        let windowInsets = insets
        // The player bar sits in this band, inside the safe area, under every page of a spread
        // alike so the pages stay the same height; no line of text or footer goes under it.
        if barReserved { insets.bottom += CGFloat(PlayerBarMetrics.height) }
        insets.top += inputs.chromeTop
        insets.bottom += inputs.chromeBottom
        let geometry = ReaderGeometry.make(size: view.bounds.size, insets: insets, em: style.em,
                                           footerHeight: ceil(style.footerFont.lineHeight))
        let key = ConfigKey(style: style.key, geometry: geometry, revision: inputs.contentRevision,
                            openLayout: openLayout ?? inputs.settings.openLayout)
        guard key != configKey || forceTarget || current == nil else { return }
        if turnInProgress, current != nil {
            deferredRebuild = (deferredRebuild ?? false) || forceTarget
            return
        }
        deferredRebuild = nil

        // The bar's place comes from the same insets (kept while the controls show) and the
        // same spread decision as the pages.
        let barFrame = PlayerBarHost.barFrame(size: view.bounds.size, insets: windowInsets,
                                              leftPage: geometry.isSpread ? geometry.textFrames.first : nil)
        laidOutBarFrame = barFrame
        report?.setBarFrame(barFrame)

        configKey = key
        self.style = style
        self.geometry = geometry
        engine.configure(style: style, pageSize: geometry.pageSize, revision: inputs.contentRevision)

        // The fraction is saved with the position, so a page that began mid-verse comes back
        // as itself after a re-layout or a relaunch.
        let position = model.position
        guard var target = engine.address(for: position, fraction: model.positionFraction) else { return }
        // While following, the place to keep is the spoken word: if the re-layout pushed it
        // off the pages that keep the old top verse, land on its page instead.
        var followed = false
        if !forceTarget, model.listening.isActive, model.listening.following, let spoken = spokenPlace(),
           !spreadShows(spoken, left: target), let page = pageAddress(holding: spoken) {
            target = page
            followed = true
        }
        guard let spread = makeSpread(left: target) else { return }
        let replaced = current != nil
        let focused = replaced && UIAccessibility.isVoiceOverRunning ? focusedVerse() : nil
        // Never animated: a fold, a font change or a jump lands straight on the right page.
        pager.setViewControllers([spread], direction: .forward, animated: false)
        isTurning = false
        prefetchNeighbours()
        if followed { settled(byHand: false) }

        if let verse = pendingFlash {
            pendingFlash = nil
            spread.loadViewIfNeeded()
            spread.flash(verse, animated: !reduceMotion)
            if !rotorMoving { UIAccessibility.post(notification: .screenChanged, argument: spread.announcement) }
        } else if replaced, UIAccessibility.isVoiceOverRunning, !rotorMoving, let focused,
                  !(model.listening.isActive && model.listening.isPlaying) {
            // The old page's elements are gone; keep VoiceOver on the same verse. Only when
            // VoiceOver was on a verse: focus in the controls stays there (the page makes room
            // for the player bar as listening starts, and must not pull VoiceOver onto a verse
            // to read it over the voice).
            spread.view.layoutIfNeeded()
            UIAccessibility.post(notification: .layoutChanged, argument: spread.accessibilityElement(for: focused))
        }
    }

    private func firstWordOnPage() -> (verse: VerseRef, word: Int?)? {
        guard let left = current?.left, let chapter = engine.paginated(left.chapterRef),
              let first = chapter.firstWord(onPage: left.pageIndex) else { return nil }
        return (VerseRef(book: left.book, chapter: left.chapter, verse: first.number), first.word)
    }

    private func focusedVerse() -> VerseRef? {
        (UIAccessibility.focusedElement(using: .notificationVoiceOver) as? VerseAccessibilityElement)?.ref
    }

    /// Ends a slide: records the page reached (if it is still the one showing), then runs any
    /// re-layout that waited for it.
    private func turnEnded(completed: Bool, reached: UIViewController?, byHand: Bool = true) {
        isTurning = false
        let deferred = deferredRebuild
        deferredRebuild = nil
        // After a jump, the jump's target wins over the page the slide reached.
        if completed, deferred != true, let reached, reached === current { settled(byHand: byHand) }
        if let deferred {
            rebuildIfNeeded(forceTarget: deferred)
            // A jump that waited for the slide is judged now that it has landed; before, the
            // check could not see it, and following would turn the page straight back.
            if deferred { stopFollowingIfJumpedAway() }
        }
        // Words kept coming while the page slid.
        followIfNeeded()
    }

    private func updateSwipeMode() {
        guard isViewLoaded else { return }
        let crossfade = reduceMotion
        swipes.forEach { $0.isEnabled = crossfade }
        let source: UIPageViewControllerDataSource? = crossfade ? nil : self
        guard (pager.dataSource == nil) != (source == nil) else { return }
        pager.dataSource = source
        // Refresh the pager's cached neighbours for the new data source.
        if let current, !turnInProgress { pager.setViewControllers([current], direction: .forward, animated: false) }
    }

    /// The status bar comes and goes with the controls and changes the safe area (on the open
    /// Duo it sits on a side edge). While the controls show at an unchanged window size, keep the
    /// insets the page was laid out with, so a tap in the middle never reflows the text; hiding
    /// the controls brings back the same real insets.
    private func readingInsets() -> UIEdgeInsets {
        let size = view.bounds.size
        if inputs?.chromeVisible == true, let laidOut = laidOutInsets, laidOut.size == size {
            return laidOut.insets
        }
        laidOutInsets = (size, view.safeAreaInsets)
        return view.safeAreaInsets
    }

    private func makeSpread(left address: PageAddress) -> SpreadViewController? {
        guard let style, let geometry, let inputs, let left = engine.valid(address),
              let leftChapter = engine.paginated(left.chapterRef) else { return nil }
        var right: SpreadViewController.Right?
        if geometry.isSpread {
            switch openLayout ?? inputs.settings.openLayout {
            case .twoPages:
                if let next = engine.next(left), let chapter = engine.paginated(next.chapterRef) {
                    right = .page(next, chapter)
                } else {
                    right = .blank
                }
            case .textAndNotes:
                right = .notes(notesContent(for: leftChapter, page: left.pageIndex))
            }
        }
        return SpreadViewController(left: left, leftChapter: leftChapter, right: right, geometry: geometry,
                                    style: style, actions: self, selection: inputs.selection, marks: marks)
    }

    private func notesContent(for chapter: PaginatedChapter, page: Int) -> NotesContent {
        let ref = chapter.typeset.ref
        let verses = chapter.verses(onPage: page).map(\.number)
        let notes = model.notes(for: ref)
        var items: [NotesContent.Item] = []
        for verse in verses {
            for note in notes[verse] ?? [] {
                items.append(.init(verse: verse, key: note.key, anchor: note.anchor, text: note.text))
            }
        }
        let argument = ref.chapter == 1 && page == 0 ? model.store.argument(of: ref.book) : nil
        let label: String
        if let first = verses.first, let last = verses.last {
            label = first == last ? "\(chapter.typeset.title):\(first)" : "\(chapter.typeset.title):\(first)\u{2013}\(last)"
        } else {
            label = chapter.typeset.title
        }
        return NotesContent(chapter: ref, verses: verses, argument: argument, items: items, footerLabel: label)
    }

    /// Records the page now showing as the reading position. A turn by hand also hides the
    /// controls; a turn made by following the voice leaves them (and the player bar) as they are.
    private func settled(byHand: Bool = true) {
        guard let spread = current else { return }
        spread.setSelection(inputs?.selection)
        prefetchNeighbours()
        guard let (ref, fraction) = spread.topVerse() else { return }
        model.readerDidShow(ref, fraction: fraction, hideControls: byHand)
    }

    /// A long chapter (Psalm 119) takes about 16-22 ms to typeset and paginate. Doing it just
    /// after a page settles keeps that work out of the next swipe; the short wait only lets the
    /// settle's own frame go out first.
    private func prefetchNeighbours() {
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, !Task.isCancelled, let left = current?.left else { return }
            if let after = engine.forward(from: left, steps: step) {
                _ = engine.paginated(after.chapterRef)
                if step == 2, let right = engine.next(after) { _ = engine.paginated(right.chapterRef) }
            }
            _ = engine.back(from: left, steps: step)
        }
    }

    // MARK: Turning

    @discardableResult
    private func turn(forward: Bool, announce: Bool = false) -> Bool {
        guard !turnInProgress, let spread = current else { return false }
        let destination = forward ? engine.forward(from: spread.left, steps: step)
                                  : engine.back(from: spread.left, steps: step)
        guard let destination, let next = makeSpread(left: destination) else { return false }
        let direction: UIPageViewController.NavigationDirection = forward ? .forward : .reverse

        if announce {
            pager.setViewControllers([next], direction: direction, animated: false)
            settled()
            UIAccessibility.post(notification: .pageScrolled, argument: next.announcement)
        } else if reduceMotion {
            UIView.transition(with: pager.view, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                              animations: { self.pager.setViewControllers([next], direction: direction, animated: false) })
            settled()
        } else {
            isTurning = true
            pager.setViewControllers([next], direction: direction, animated: true) { [weak self] _ in
                guard let self else { return }
                // A scroll-style pager can keep stale neighbours after an animated set; setting
                // the same page again without animation refreshes them.
                Task { @MainActor in
                    if self.current === next { self.pager.setViewControllers([next], direction: direction, animated: false) }
                }
                turnEnded(completed: true, reached: next)
            }
        }
        return true
    }

    /// A page turned by the person (swipe, edge tap, VoiceOver) during a listening session: the
    /// audio keeps going and the page stays where they put it.
    @discardableResult
    private func turnByHand(forward: Bool, announce: Bool = false) -> Bool {
        let turned = turn(forward: forward, announce: announce)
        if turned { model.listening.stopFollowing() }
        return turned
    }

    // MARK: Listening

    /// Watches the listening state directly rather than through SwiftUI, so a new word costs
    /// one main-actor hop and a few layer moves, not a SwiftUI update of the reader.
    private func observeListening() {
        withObservationTracking {
            let listening = model.listening
            _ = listening.isActive
            _ = listening.currentVerse
            _ = listening.currentWord
            _ = listening.following
            _ = listening.followToken
        } onChange: { [weak self] in
            // Fires before the change lands; read the new values once the model call is done.
            Task { @MainActor [weak self] in
                guard let self else { return }
                listeningChanged()
                observeListening()
            }
        }
    }

    private func listeningChanged() {
        let listening = model.listening
        marks.update(listening.isActive ? listening.currentVerse.map { ReadAlongState(verse: $0, word: listening.currentWord) } : nil)
        if listening.isActive != barReserved {
            barReserved = listening.isActive
            // Re-paginates once for the bar's band, keeping the place, without animation.
            rebuildIfNeeded()
        }
        lastFollowToken = listening.followToken
        announceChapterIfNeeded()
        followIfNeeded()
    }

    /// While the voice plays, VoiceOver stays quiet: no word, verse or page is announced. The
    /// one exception is the voice moving on into a new chapter, said once, after anything
    /// VoiceOver is already saying, and only if the reader has not turned it off.
    private func announceChapterIfNeeded() {
        let listening = model.listening
        let chapter = listening.isActive ? listening.currentVerse?.chapterRef : nil
        defer { heardChapter = chapter }
        guard let chapter, let heard = heardChapter, heard != chapter, listening.isPlaying,
              model.settings.announceChapters, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement,
                             argument: NSAttributedString(string: model.format(chapter),
                                                          attributes: [.accessibilitySpeechQueueAnnouncement: true]))
    }

    /// The spoken word as a character in its typeset chapter (the verse start before its
    /// first word).
    private func spokenPlace() -> (chapter: ChapterRef, index: Int)? {
        guard let state = marks.state, let chapter = engine.paginated(state.verse.chapterRef),
              let span = chapter.typeset.verse(number: state.verse.verse) else { return nil }
        var word = span.words.first
        if let w = state.word, w >= 0, w < span.words.count { word = span.words[w] }
        return (state.verse.chapterRef, word?.location ?? span.range.location)
    }

    /// Whether the spread whose left page is `left` shows the character: the left page, and the
    /// right page too when it holds text.
    private func spreadShows(_ place: (chapter: ChapterRef, index: Int), left: PageAddress) -> Bool {
        var address: PageAddress? = left
        for _ in 0..<step {
            guard let page = address else { break }
            if page.chapterRef == place.chapter, let chapter = engine.paginated(page.chapterRef),
               chapter.pageContains(character: place.index, page: page.pageIndex) { return true }
            address = engine.next(page)
        }
        return false
    }

    private func pageAddress(holding place: (chapter: ChapterRef, index: Int)) -> PageAddress? {
        guard let chapter = engine.paginated(place.chapter) else { return nil }
        return PageAddress(place.chapter, pageIndex: chapter.pageIndex(forCharacter: place.index))
    }

    /// While following, turns to the page holding the spoken word once it is off the pages
    /// showing. Runs for every word, so it costs a few lookups unless a turn is due. A spread
    /// turns when the word passes its right page; the word's page becomes the new left page.
    private func followIfNeeded() {
        let listening = model.listening
        guard listening.isActive, listening.following, !turnInProgress, deferredRebuild == nil,
              let spread = current, let spoken = spokenPlace(), !spreadShows(spoken, left: spread.left),
              let target = pageAddress(holding: spoken), let next = makeSpread(left: target) else { return }
        let left = spread.left
        let forward = target.chapterRef != left.chapterRef ? target.chapterRef > left.chapterRef
                                                         : target.pageIndex > left.pageIndex
        let direction: UIPageViewController.NavigationDirection = forward ? .forward : .reverse
        // No VoiceOver announcement: the person is listening, not navigating. If VoiceOver was
        // resting on the page, the turn takes that element away and VoiceOver would read
        // whatever it lands on next, over the voice; the player takes the focus instead.
        if UIAccessibility.isVoiceOverRunning, voiceOverIsOnPage(spread) { report?.requestPlayerFocus() }
        if reduceMotion {
            pager.setViewControllers([next], direction: direction, animated: false)
            settled(byHand: false)
        } else {
            isTurning = true
            pager.setViewControllers([next], direction: direction, animated: true) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    if self.current === next { self.pager.setViewControllers([next], direction: direction, animated: false) }
                }
                turnEnded(completed: true, reached: next, byHand: false)
            }
        }
    }

    /// A jump from the controls (search, a reference, back) that lands away from the spoken
    /// word stops following, as a turn by hand does; otherwise the next word would pull the
    /// page straight back. A jump made together with a follow request ("Listen from here")
    /// leaves following on.
    private func stopFollowingIfJumpedAway() {
        let listening = model.listening
        guard listening.isActive, listening.following, listening.followToken == lastFollowToken,
              deferredRebuild == nil, let spread = current, let spoken = spokenPlace(),
              !spreadShows(spoken, left: spread.left) else { return }
        listening.stopFollowing()
    }

    // MARK: UIPageViewControllerDataSource

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let spread = viewController as? SpreadViewController,
              let address = engine.back(from: spread.left, steps: step) else { return nil }
        return makeSpread(left: address)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let spread = viewController as? SpreadViewController,
              let address = engine.forward(from: spread.left, steps: step) else { return nil }
        return makeSpread(left: address)
    }

    // MARK: UIPageViewControllerDelegate

    func pageViewController(_ pageViewController: UIPageViewController,
                            willTransitionTo pendingViewControllers: [UIViewController]) {
        isTurning = true
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        // Only the person's own swipe reaches here; turns set in code do not call the delegate.
        if completed { model.listening.stopFollowing() }
        turnEnded(completed: completed, reached: pageViewController.viewControllers?.first)
    }

    // MARK: Touch

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let spread = current, let inputs else { return }
        let point = gesture.location(in: view)
        if let verse = spread.personalNote(at: view.convert(point, to: spread.view)) {
            pageRequestsMyNote(verse)
            return
        }
        if inputs.settings.showNoteMarkers, let (marker, chapter) = spread.marker(at: view.convert(point, to: spread.view)) {
            pageRequestsNotes(for: marker, in: chapter)
            return
        }
        let width = view.bounds.width
        // An old word's meaning, for a tap on a marked word away from the page-turning edges,
        // and not over the voice while it plays.
        if point.x >= width * 0.22, point.x <= width * 0.78, inputs.settings.markOldWords,
           !(model.listening.isActive && model.listening.isPlaying),
           let (word, _, rect) = spread.oldWord(at: view.convert(point, to: spread.view)) {
            showOldWord(word, at: spread.view.convert(rect, to: view))
            return
        }
        if point.x < width * 0.22 {
            turnByHand(forward: false)
        } else if point.x > width * 0.78 {
            turnByHand(forward: true)
        } else {
            model.chromeVisible.toggle()
        }
    }

    private func showOldWord(_ word: OldWordSpan, at rect: CGRect) {
        guard presentedViewController == nil, let style else { return }
        let controller = OldWordPopoverController(word: word, style: style)
        controller.modalPresentationStyle = .popover
        if let popover = controller.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = rect.insetBy(dx: 0, dy: -2)
            popover.permittedArrowDirections = [.up, .down]
            popover.delegate = self
        }
        present(controller, animated: !(inputs?.reduceMotion ?? false))
    }

    /// A popover on the phone too, not a sheet.
    func adaptivePresentationStyle(for controller: UIPresentationController,
                                   traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }

    @objc private func handleSwipe(_ gesture: UISwipeGestureRecognizer) {
        guard gesture.state == .ended else { return }
        turnByHand(forward: gesture.direction == .left)
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let spread = current,
              let verse = spread.verse(at: gesture.location(in: spread.view)) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        pageRequestsSelection(verse)
    }

    // MARK: ReaderPageActions

    func pageRequestsTurn(forward: Bool) -> Bool {
        turnByHand(forward: forward, announce: true)
    }

    func pageRequestsNotes(for marker: MarkerSpan, in chapter: ChapterRef) {
        // A notes page already showing this verse's notes answers the tap itself.
        if let notes = current?.notesView, notes.shows(marker, in: chapter) {
            notes.reveal(marker)
            return
        }
        model.notesRequest = VerseRef(book: chapter.book, chapter: chapter.chapter, verse: marker.verse)
    }

    func pageRequestsSelection(_ verse: VerseRef) {
        model.selection = verse
    }

    func pageRequestsMyNote(_ verse: VerseRef) {
        openMyNote(verse)
    }

    func pageSavedSummary(for verse: VerseRef) -> String? {
        var parts: [String] = []
        if model.isBookmarked(verse) { parts.append(String(localized: "bookmarked")) }
        if let colour = model.highlightColor(for: verse) { parts.append(String(localized: "highlighted \(colour.displayName.lowercased())")) }
        // "My note" is what the app calls a personal note everywhere; a plain "note" would
        // read as one of the Geneva notes.
        if model.note(for: verse) != nil { parts.append(String(localized: "has my note")) }
        guard let first = parts.first else { return nil }
        parts[0] = first.prefix(1).uppercased() + first.dropFirst()
        return parts.joined(separator: ", ")
    }

    var pageControlsVisible: Bool { model.chromeVisible }

    func pageRequestsControlsToggle() {
        let wanted = !model.chromeVisible
        model.chromeVisible = wanted
        // The model keeps the controls on screen while VoiceOver or Switch Control runs, so
        // say what happened rather than what was asked for.
        let message = if model.chromeVisible == wanted {
            wanted ? String(localized: "Controls shown") : String(localized: "Controls hidden")
        } else {
            String(localized: "The controls stay on screen while VoiceOver or Switch Control is on.")
        }
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    // MARK: VoiceOver gestures
    //
    // VoiceOver sends each of these to the element in focus and then up through the views that
    // hold it, so `ReaderHostView` passes them here; the overrides on the controller itself
    // cover a caller that walks the responder chain instead.

    /// Three-finger swipe anywhere in the reader: left or right turns the page and announces
    /// the new place ("Psalm 23, page 2 of 3"). False at either end of the Bible, which
    /// VoiceOver marks with its own sound.
    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: pageRequestsTurn(forward: true)
        case .right, .previous: pageRequestsTurn(forward: false)
        default: false
        }
    }

    /// Magic Tap (two-finger double tap): play or pause the reading. With no session open it
    /// does what the Play button in the controls does: carries on where listening stopped if
    /// that is in the chapter being read, else starts at the first word on the page.
    override func accessibilityPerformMagicTap() -> Bool {
        let listening = model.listening
        if listening.isActive {
            listening.togglePlay()
            return true
        }
        // No voice in this build: leave the gesture to the system.
        guard listening.isAvailable else { return false }
        // A book not downloaded yet: offer the download, as the Listen button does.
        if model.needsNarrationDownload(at: model.position) {
            model.narration.offer()
            return true
        }
        // The Play button is dimmed for a book with no recording; here the gesture says why.
        guard listening.canListen(at: model.position) else {
            UIAccessibility.post(notification: .announcement, argument: String(localized: "There is no recording for this chapter."))
            return true
        }
        if listening.resumePoint?.verse.chapterRef == model.position.chapterRef, listening.resume() { return true }
        let started = firstWordOnPage().map { listening.start(at: $0.verse, word: $0.word) }
            ?? listening.start(at: model.position)
        if !started {
            UIAccessibility.post(notification: .announcement,
                                 argument: listening.problem?.message ?? String(localized: "Listening could not start here."))
        }
        return true
    }

    /// Escape (two-finger scrub): lets go of a selected verse, which also closes its menu;
    /// otherwise goes back after a jump, as the Back button in the controls does.
    override func accessibilityPerformEscape() -> Bool {
        if model.selection != nil {
            model.selection = nil
            return true
        }
        guard model.canGoBack else { return false }
        model.goBack()
        return true
    }
}

// MARK: VoiceOver: verse actions and rotors

extension ReaderHostController {
    /// The actions VoiceOver offers on every verse, before the ones the page adds itself (old
    /// words, Geneva notes, the verse menu): what the verse menu does most, without opening it.
    func pageVerseActions(for verse: VerseRef, source: UIView, rect: CGRect) -> [UIAccessibilityCustomAction] {
        var list: [UIAccessibilityCustomAction] = []
        let listening = model.listening
        if listening.isAvailable, listening.canListen(at: verse) || model.needsNarrationDownload(at: verse) {
            list.append(action(String(localized: "Listen from here")) { [weak self] in self?.listen(from: verse) })
        }
        if model.isBookmarked(verse) {
            list.append(action(String(localized: "Remove bookmark")) { [weak self] in
                self?.model.removeBookmark(verse)
                Self.announce(String(localized: "Bookmark removed"))
            })
        } else {
            list.append(action(String(localized: "Add bookmark")) { [weak self] in
                self?.model.addBookmark(verse)
                Self.announce(String(localized: "Bookmarked"))
            })
        }
        if model.highlightColor(for: verse) != nil {
            list.append(action(String(localized: "Remove highlight")) { [weak self] in
                self?.model.removeHighlight(verse)
                Self.announce(String(localized: "Highlight removed"), redrawn: true)
            })
        } else {
            // The colour last chosen; another colour is in Verse options.
            let colour = lastHighlightColour
            let name = colour.displayName.lowercased()
            list.append(action(String(localized: "Highlight \(name)")) { [weak self] in
                self?.model.highlight(verse, color: colour)
                Self.announce(String(localized: "highlighted \(name)"), redrawn: true)
            })
        }
        list.append(action(model.note(for: verse) == nil ? String(localized: "Add my note") : String(localized: "My note")) {
            [weak self] in self?.pageRequestsMyNote(verse)
        })
        list.append(action(String(localized: "Copy")) { [weak self] in
            guard let self else { return }
            UIPasteboard.general.string = model.citation(for: verse)
            Self.announce(String(localized: "Copied"))
        })
        list.append(action(String(localized: "Share")) { [weak self, weak source] in
            guard let self, let source else { return }
            share(verse, from: source, rect: rect)
        })
        return list
    }

    private func action(_ name: String, _ perform: @escaping @MainActor () -> Void) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: name) { _ in
            perform()
            return true
        }
    }

    /// `redrawn`: the action redraws the page, and VoiceOver reads the verse again on its new
    /// page first; the confirmation waits so that reading does not cut it off.
    private static func announce(_ text: String, redrawn: Bool = false) {
        guard redrawn else {
            UIAccessibility.post(notification: .announcement, argument: text)
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    /// The colour of the most recent highlight, so "Highlight" repeats the reader's own choice.
    private var lastHighlightColour: HighlightColor {
        model.library.highlights.max { $0.date < $1.date }?.color ?? .yellow
    }

    /// As "Listen from here" in the verse menu. VoiceOver then moves to the player, so the page
    /// turning under the voice never takes the focus away.
    private func listen(from verse: VerseRef) {
        if model.needsNarrationDownload(at: verse) {
            model.narration.offer()
            return
        }
        if model.listening.start(at: verse) {
            report?.requestPlayerFocus()
        } else {
            Self.announce(model.listening.problem?.message ?? String(localized: "Listening could not start here."))
        }
    }

    private func share(_ verse: VerseRef, from source: UIView, rect: CGRect) {
        guard presentedViewController == nil else { return }
        let sheet = UIActivityViewController(activityItems: [model.citation(for: verse)], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = source
            popover.sourceRect = rect
        }
        present(sheet, animated: !reduceMotion)
    }

    /// Whether VoiceOver's focus is on something drawn on this spread (a verse, a heading, a
    /// footer), which a page turn takes away.
    private func voiceOverIsOnPage(_ spread: SpreadViewController) -> Bool {
        guard spread.isViewLoaded, let focused = UIAccessibility.focusedElement(using: .notificationVoiceOver) else { return false }
        if let view = focused as? UIView { return view.isDescendant(of: spread.view) }
        if let element = focused as? UIAccessibilityElement, let container = element.accessibilityContainer as? UIView {
            return container.isDescendant(of: spread.view)
        }
        return false
    }

    // MARK: Rotors

    /// Verses (crossing pages), chapters, and the reader's bookmarks, highlights and notes
    /// across the whole Bible. Each moves the page itself and hands VoiceOver the element.
    func makeRotors() -> [UIAccessibilityCustomRotor] {
        [UIAccessibilityCustomRotor(name: String(localized: "Verses")) { [weak self] in self?.verseRotor($0) },
         UIAccessibilityCustomRotor(name: String(localized: "Chapters")) { [weak self] in self?.chapterRotor($0) },
         savedRotor(String(localized: "Bookmarks")) { $0.library.bookmarks.map(\.ref) },
         savedRotor(String(localized: "Highlights")) { $0.library.highlights.map(\.ref) },
         savedRotor(String(localized: "My notes")) { $0.library.notes.map(\.ref) }]
    }

    private func rotorVerse(_ predicate: UIAccessibilityCustomRotorSearchPredicate) -> VerseRef? {
        (predicate.currentItem.targetElement as? VerseAccessibilityElement)?.ref
    }

    /// The next or previous verse; past the last verse on the spread the page turns.
    private func verseRotor(_ predicate: UIAccessibilityCustomRotorSearchPredicate) -> UIAccessibilityCustomRotorItemResult? {
        guard let spread = current else { return nil }
        let forward = predicate.searchDirection == .next
        let elements = spread.verseElements
        if let focused = predicate.currentItem.targetElement as? VerseAccessibilityElement,
           let index = elements.firstIndex(where: { $0 === focused }) {
            let next = index + (forward ? 1 : -1)
            if elements.indices.contains(next) { return UIAccessibilityCustomRotorItemResult(targetElement: elements[next], targetRange: nil) }
        } else if let first = forward ? elements.first : elements.last {
            return UIAccessibilityCustomRotorItemResult(targetElement: first, targetRange: nil)
        }
        guard let turned = turnForRotor(forward: forward),
              let target = forward ? turned.verseElements.first : turned.verseElements.last else { return nil }
        return UIAccessibilityCustomRotorItemResult(targetElement: target, targetRange: nil)
    }

    /// The start of the next chapter, or of the previous one.
    private func chapterRotor(_ predicate: UIAccessibilityCustomRotorSearchPredicate) -> UIAccessibilityCustomRotorItemResult? {
        let here = rotorVerse(predicate)?.chapterRef ?? current?.left.chapterRef ?? model.position.chapterRef
        let target = predicate.searchDirection == .next ? model.store.nextChapter(after: here)
                                                        : model.store.previousChapter(before: here)
        guard let target, let spread = jumpForRotor(to: model.store.firstVerse(of: target)),
              let element = spread.firstElement as? NSObject else { return nil }
        return UIAccessibilityCustomRotorItemResult(targetElement: element, targetRange: nil)
    }

    /// The next or previous saved verse in Bible order, wherever it is.
    private func savedRotor(_ name: String, refs: @escaping @MainActor (AppModel) -> [VerseRef]) -> UIAccessibilityCustomRotor {
        UIAccessibilityCustomRotor(name: name) { [weak self] predicate in
            guard let self else { return nil }
            let here = rotorVerse(predicate) ?? model.position
            let saved = refs(model)
            let target = predicate.searchDirection == .next ? saved.filter { $0 > here }.min() : saved.filter { $0 < here }.max()
            guard let target else { return nil }
            if let element = current?.verseElement(for: target) {
                return UIAccessibilityCustomRotorItemResult(targetElement: element, targetRange: nil)
            }
            guard let element = jumpForRotor(to: target)?.verseElement(for: target) else { return nil }
            return UIAccessibilityCustomRotorItemResult(targetElement: element, targetRange: nil)
        }
    }

    /// A page turn made at once, for a rotor that must hand VoiceOver an element of the new page.
    private func turnForRotor(forward: Bool) -> SpreadViewController? {
        guard !turnInProgress, let spread = current,
              let destination = forward ? engine.forward(from: spread.left, steps: step) : engine.back(from: spread.left, steps: step),
              let next = makeSpread(left: destination) else { return nil }
        pager.setViewControllers([next], direction: forward ? .forward : .reverse, animated: false)
        settled()
        model.listening.stopFollowing()
        next.view.layoutIfNeeded()
        return next
    }

    /// A jump made at once (it goes on the back stack like any other), for the same reason.
    private func jumpForRotor(to verse: VerseRef) -> SpreadViewController? {
        model.go(to: verse)
        inputs?.jumpToken = model.jumpToken
        inputs?.selection = nil
        lastJumpToken = model.jumpToken
        pendingFlash = model.position
        rotorMoving = true
        defer { rotorMoving = false }
        rebuildIfNeeded(forceTarget: true)
        stopFollowingIfJumpedAway()
        current?.view.layoutIfNeeded()
        return current
    }
}

/// The reader's root view: hands VoiceOver's three-finger swipe, Magic Tap and Escape to the
/// host from wherever the focus is in the reader.
private final class ReaderHostView: UIView {
    weak var host: ReaderHostController?

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        host?.accessibilityScroll(direction) ?? false
    }

    override func accessibilityPerformMagicTap() -> Bool {
        host?.accessibilityPerformMagicTap() ?? false
    }

    override func accessibilityPerformEscape() -> Bool {
        host?.accessibilityPerformEscape() ?? false
    }
}
