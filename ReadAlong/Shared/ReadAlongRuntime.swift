import AVFoundation
import GenevaCore
import Observation
import UIKit
import os
#if os(tvOS)
import GameController
import TVServices
#endif

/// Everything listening needs from the system on Apple TV and Apple Vision Pro: the player, the
/// tick that moves the word mark, the audio session, Now Playing and the remote's commands, the
/// screen kept awake while the voice reads, and the narration fetched a book at a time
/// (`NarrationOnDemand`). The iPhone's `ListeningRuntime` does the same for its reader; this one
/// is smaller because there is no page to turn and no CarPlay.
@MainActor @Observable
final class ReadAlongRuntime {
    let model: AppModel
    /// The narration a book at a time.
    let books: NarrationOnDemand
    /// Set when listening was asked for before the reader agreed to downloads: the card asks, and
    /// on yes listening starts here.
    var consentRequest: VerseRef?
    /// The verse a start is waiting on while its book downloads.
    private(set) var pendingStart: VerseRef?

    @ObservationIgnored private let output: AudioOutput
    @ObservationIgnored private var nowPlaying: NowPlayingController!
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sessionActive = false
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var watchers: [Task<Void, Never>] = []
    @ObservationIgnored private let log = Logger(subsystem: "com.manugames.geneva", category: "read-along")

    private var listening: ListeningModel { model.listening }

    init(model: AppModel) {
        self.model = model
        var source = NarrationPacks.source(timing: model.listening.timing)
        #if DEBUG
        // `-readAlongAsDownload 1`: as a store build, with no narration inside (the card, the downloads).
        if UserDefaults.standard.bool(forKey: "readAlongAsDownload") { source = .download }
        #endif
        output = AudioOutput { [source] file in NarrationPacks.url(of: file, source: source) }
        let fetcher: (any NarrationFetching)? = source == .download ? AssetPackFetcher() : nil
        books = NarrationOnDemand(narration: model.narration, fetcher: fetcher,
                                  saveDirectory: model.saveDirectory)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        } catch {
            log.error("Audio session category failed: \(error.localizedDescription, privacy: .public)")
        }
        output.willPlay = { [weak self] in self?.activateSession() }
        model.listening.attach(output)
        model.listening.audioFileAvailable = { [output, source] file in
            source == .download ? true : output.hasAudio(file: file)
        }
        let narration = model.narration
        narration.start(source: source, fetcher: fetcher)
        // Which books are on the device; never the whole download, and never the iPhone's card.
        Task { await narration.refresh(askIfUndecided: false) }
        #if os(tvOS)
        let verseByVerse = true
        #else
        let verseByVerse = false
        #endif
        // Control Center, the iPhone's Remote, a TV's own remote over HDMI-CEC and Siri ("pause")
        // all arrive here. Play with nothing open starts through `listen`, which fetches the book.
        nowPlaying = NowPlayingController(model: model, verseByVerse: verseByVerse) { [weak self] ref in
            Task { await self?.listen(from: ref) }
        }
        nowPlaying.installCommands()
        observeSystem()
        observeModel()
        #if os(tvOS)
        observeControllers()
        #endif
    }

    // MARK: Listening

    /// Listens from a verse: the book's narration is fetched first if it is not here (asking
    /// once, the first time), then the voice starts and the page follows it.
    func listen(from ref: VerseRef) async {
        guard listening.isAvailable, listening.timing.hasTiming(ref.book) else { return }
        if !books.isReady(ref.book) {
            if books.needsConsent {
                consentRequest = ref
                return
            }
            pendingStart = ref
            let ready = await books.ensure(ref.book)
            guard pendingStart == ref else { return }
            pendingStart = nil
            guard ready else { return }
        } else {
            Task { await books.ensure(ref.book) }   // marks it used, keeps the shelf in budget
        }
        _ = listening.start(at: ref)
    }

    /// The card's yes: downloads are allowed, and listening starts where it was asked for.
    func allowDownloads() {
        books.allow()
        let ref = consentRequest
        consentRequest = nil
        if let ref { Task { await listen(from: ref) } }
    }

    func declineDownloads() {
        consentRequest = nil
    }

    /// Play or pause. With no session, carries on where listening last stopped in this chapter,
    /// else starts at `fallback`.
    func togglePlay(from fallback: VerseRef) {
        if listening.isPlaying {
            listening.pause()
        } else if listening.isActive {
            if !listening.resume() { Task { await listen(from: fallback) } }
        } else if let point = listening.resumePoint, point.verse.chapterRef == fallback.chapterRef,
                  books.isReady(point.verse.book), listening.resume() {
            return
        } else {
            Task { await listen(from: fallback) }
        }
    }

    /// Stops waiting for a download the reader no longer wants (they left the passage).
    func cancelPendingStart() {
        pendingStart = nil
    }

    // MARK: Model

    private struct State: Equatable {
        var isActive: Bool
        var isPlaying: Bool
        var revision: Int
    }

    private func observeModel() {
        let listening = model.listening
        let states = Observations {
            State(isActive: listening.isActive, isPlaying: listening.isPlaying, revision: listening.nowPlayingRevision)
        }
        watchers.append(Task { [weak self] in
            var previous: State?
            for await state in states {
                guard let self else { return }
                self.apply(state, previous: previous)
                previous = state
            }
        })
        // The place follows the voice, so "Continue" opens where the voice was.
        let verses = Observations { listening.currentVerse }
        watchers.append(Task { [weak self] in
            var chapter: ChapterRef?
            for await verse in verses {
                guard let self, let verse else { continue }
                self.model.readerDidShow(verse, hideControls: false)
                self.prefetchNextBook(after: verse)
                self.nowPlaying.refresh(output: self.output)
                if verse.chapterRef != chapter {
                    chapter = verse.chapterRef
                    self.publishPlace()
                }
            }
        })
        // The voice ran into a book that is not here yet: fetch it, then carry on.
        let problems = Observations { listening.problem }
        watchers.append(Task { [weak self] in
            for await problem in problems {
                guard let self, case .notDownloaded(let book)? = problem, self.books.allowed else { continue }
                let at = listening.currentVerse
                if await self.books.ensure(book), let at, at.book != book {
                    // The session stopped at the end of the book before; start the new one.
                    if let first = self.model.store.firstChapter(of: book) {
                        await self.listen(from: self.model.store.firstVerse(of: first))
                    }
                }
            }
        })
    }

    private func apply(_ state: State, previous: State?) {
        if state.isActive && state.isPlaying {
            startTicking()
        } else {
            stopTicking()
            output.volume = 1
        }
        if previous?.isActive == true && !state.isActive { deactivateSession() }
        // Keep the screen saver away while the voice reads: the words are the point.
        UIApplication.shared.isIdleTimerDisabled = state.isActive && state.isPlaying
        nowPlaying.refresh(output: output)
    }

    /// While the last chapter of a book plays, the next book comes down, so the voice carries on.
    private func prefetchNextBook(after verse: VerseRef) {
        guard let info = model.store.book(verse.book), verse.chapter == info.chapterCount,
              let next = listening.timing.nextBookWithTiming(after: verse.book) else { return }
        books.prefetch(next)
    }

    // MARK: Tick

    /// 30 times a second while playing: the word mark moves with the voice.
    private func startTicking() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.listening.tick()
                self?.fade()
            }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Sleep timer

    /// The sleep timer's choices, one press of the bar's control each: off, the end of the
    /// chapter, 15, 30 and 60 minutes.
    var sleepChoice: ReadAlongSleep {
        switch listening.sleepTimer {
        case .off: .off
        case .endOfChapter: .endOfChapter
        case .until: .minutes(listening.activeSleepMinutes ?? 0)
        }
    }

    func cycleSleepTimer() {
        switch sleepChoice.next {
        case .off: listening.setSleepTimer(.off)
        case .endOfChapter: listening.setSleepTimer(.endOfChapter)
        case .minutes(let minutes): listening.setSleepTimer(minutes: minutes)
        }
    }

    /// The last seconds of a timed sleep timer fade the voice out; then the core pauses it.
    private static let fadeSeconds: TimeInterval = 8

    private func fade() {
        let target = listening.sleepTimeRemaining.map { Float(min(max($0 / Self.fadeSeconds, 0), 1)) } ?? 1
        if output.volume != target { output.volume = target }
    }

    // MARK: Leaving

    /// The app went to the background: the screen may sleep again, and the place is saved where
    /// the Top Shelf reads it.
    func didLeave() {
        UIApplication.shared.isIdleTimerDisabled = false
        publishPlace()
    }

    /// Writes the summary the Top Shelf shows (the place, today's plan reading) to the App Group.
    func publishPlace() {
        #if os(tvOS)
        guard let container = AppGroup.containerURL() else { return }
        let snapshot = WidgetSnapshot(model: model, dayTitle: ReadAlongPlanText.dayTitle)
        guard WidgetSnapshot.load(from: container) != snapshot else { return }
        try? snapshot.save(to: container)
        TVTopShelfContentProvider.topShelfContentDidChange()
        #endif
    }

    // MARK: Game controllers

    #if os(tvOS)
    /// A game controller moves the focus by itself (A selects, B goes back); its Menu (start)
    /// button plays and pauses, as the remote's Play/Pause does.
    private func observeControllers() {
        GCController.controllers().forEach(attach)
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { GCController.controllers().forEach { self?.attach($0) } }
        })
    }

    private func attach(_ controller: GCController) {
        controller.extendedGamepad?.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.togglePlay(from: self.listening.currentVerse ?? self.model.position)
            }
        }
    }
    #endif

    // MARK: Audio session

    private func activateSession() {
        guard !sessionActive else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            sessionActive = true
        } catch {
            log.error("Audio session activation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func deactivateSession() {
        resumeAfterInterruption = false
        guard sessionActive else { return }
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func observeSystem() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
            MainActor.assumeIsolated {
                switch type {
                case .began: self?.interrupted()
                case .ended: self?.interruptionEnded(shouldResume: options.contains(.shouldResume))
                default: break
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated {
                // Headphones or an AirPlay speaker gone: never carry on somewhere else.
                guard reason == .oldDeviceUnavailable, let self, self.listening.isPlaying else { return }
                self.listening.pause()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mediaServicesReset() }
        })
    }

    private func interrupted() {
        sessionActive = false
        output.noteSystemPaused()
        resumeAfterInterruption = listening.isActive && listening.isPlaying
        if listening.isPlaying { listening.pause() }
    }

    private func interruptionEnded(shouldResume: Bool) {
        let resume = resumeAfterInterruption && shouldResume && listening.isActive && !listening.isPlaying
        resumeAfterInterruption = false
        if resume { listening.resume() }
    }

    private func mediaServicesReset() {
        sessionActive = false
        resumeAfterInterruption = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        output.discardPlayers()
        listening.audioOutputWasReset()
        nowPlaying.installCommands()
        nowPlaying.refresh(output: output)
    }
}

extension BibleStore {
    /// The first chapter of a book, or nil when the book is not in this Bible.
    func firstChapter(of book: String) -> ChapterRef? {
        guard self.book(book) != nil else { return nil }
        return ChapterRef(book: book, chapter: 1)
    }
}

/// The sleep timer as the bar shows it.
enum ReadAlongSleep: Equatable {
    case off
    case endOfChapter
    case minutes(Int)

    var next: ReadAlongSleep {
        switch self {
        case .off: .endOfChapter
        case .endOfChapter: .minutes(ListeningModel.sleepTimerMinutes.first ?? 15)
        case .minutes(let m):
            ListeningModel.sleepTimerMinutes.first { $0 > m }.map { .minutes($0) } ?? .off
        }
    }

    var displayName: String {
        switch self {
        case .off: String(localized: "Off")
        case .endOfChapter: String(localized: "End of chapter")
        case .minutes(let m): String(localized: "\(m) minutes")
        }
    }
}
