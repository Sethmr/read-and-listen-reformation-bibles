import AVFoundation
import GenevaCore
import MediaPlayer
import Observation
import UIKit
import os

/// Everything listening needs from the system: the player, the tick, the audio session, the
/// lock screen and remote commands, and keeping the screen awake. The app makes one at launch
/// and keeps it for its lifetime.
final class ListeningRuntime {
    private let model: AppModel
    private let output: AudioOutput
    /// Where the audio comes from in this build (inside the app, or downloaded packs).
    let narrationSource: NarrationSource
    private let ticker = ListeningTicker()
    private let nowPlaying: NowPlayingController
    private let log = Logger(subsystem: "com.manugames.geneva", category: "listening")

    private var sessionActive = false
    private var resumeAfterInterruption = false
    private var holdsScreenAwake = false
    private var observers: [any NSObjectProtocol] = []
    private var observeTask: Task<Void, Never>?
    private var prepareTask: Task<Void, Never>?
    private var readingBookTask: Task<Void, Never>?
    /// Before iOS 26 only (`trackModel`, `trackReadingBook`): the values last acted on.
    private var trackedState: State?
    private var trackedBook: String?

    private var listening: ListeningModel { model.listening }

    init(model: AppModel) {
        self.model = model
        let source = NarrationPacks.source(timing: model.listening.timing)
        narrationSource = source
        output = AudioOutput { file in NarrationPacks.url(of: file, source: source) }
        nowPlaying = NowPlayingController(model: model)
        configureSession()
        output.willPlay = { [weak self] in self?.activateSession() }
        model.listening.attach(output)
        // "Listen from here" is offered only where the track's audio file is on the device. A
        // downloaded book is known by `Narration` (`bookOnDevice`), so its files are not looked
        // up one by one on the main actor; the player still reports a file that is not there.
        model.listening.audioFileAvailable = { [output] file in
            source == .download ? true : output.hasAudio(file: file)
        }
        let narration = model.narration
        #if DEBUG
        let ask = !DebugLaunch.isScripted
        #else
        let ask = true
        #endif
        // At once, so a play at launch finds the books saved as downloaded; the system is asked
        // in the background (about 3 s on the first call, while its helper starts).
        narration.start(source: source, fetcher: Self.packFetcher(for: source))
        let log = self.log
        Task {
            let started = Date()
            await narration.refresh(askIfUndecided: ask)
            log.info("Narration \(String(describing: source), privacy: .public): \(narration.booksOnDevice, privacy: .public) of \(narration.books.count, privacy: .public) books on the device, checked in \(Int(Date().timeIntervalSince(started) * 1000), privacy: .public) ms")
        }
        ticker.onTick = { [weak self] in self?.tick() }
        nowPlaying.installCommands()
        observeSystem()
        observeModel()
        observeReadingBook()
    }

    // MARK: Model

    private struct State: Equatable, Sendable {
        var isActive: Bool
        var isPlaying: Bool
        var revision: Int
    }

    private func observeModel() {
        if #available(iOS 26.0, *) {
            let listening = model.listening
            let states = Observations {
                State(isActive: listening.isActive, isPlaying: listening.isPlaying,
                      revision: listening.nowPlayingRevision)
            }
            observeTask = Task { [weak self] in
                var previous: State?
                for await state in states {
                    guard let self else { return }
                    self.apply(state, previous: previous)
                    previous = state
                }
            }
        } else {
            // iOS 17 and 18 have no `Observations`. The same values come from asking
            // `withObservationTracking` again after every change. Started from a task, as
            // above, so the first value is acted on at the same moment on every system.
            observeTask = Task { [weak self] in self?.trackModel() }
        }
    }

    /// Before iOS 26: reads the state, acts on it, and asks to be told of the next change.
    private func trackModel() {
        let listening = model.listening
        let state = withObservationTracking {
            State(isActive: listening.isActive, isPlaying: listening.isPlaying,
                  revision: listening.nowPlayingRevision)
        } onChange: { [weak self] in
            // Fires before the change lands; read the new values once the model call is done.
            Task { @MainActor [weak self] in self?.trackModel() }
        }
        apply(state, previous: trackedState)
        trackedState = state
    }

    /// Reads the timing of the book being read ahead of need and off the main actor.
    /// `canListen` needs it to name the verse's audio file, and the reader's controls ask
    /// that on the main actor; this way the file is already in memory when they do.
    private func observeReadingBook() {
        if #available(iOS 26.0, *) {
            let model = self.model
            let timing = model.listening.timing
            let books = Observations { model.position.book }
            readingBookTask = Task {
                var previous: String?
                for await book in books where book != previous {
                    previous = book
                    guard timing.hasTiming(book) else { continue }
                    Task.detached(priority: .utility) { timing.preload(book) }
                }
            }
        } else {
            // iOS 17 and 18: the same by `withObservationTracking`, as in `observeModel`.
            readingBookTask = Task { [weak self] in self?.trackReadingBook() }
        }
    }

    /// Before iOS 26: preloads the timing of the book being read when the book changes, and
    /// asks to be told when the reading position next moves.
    private func trackReadingBook() {
        let model = self.model
        let book = withObservationTracking {
            model.position.book
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.trackReadingBook() }
        }
        guard book != trackedBook else { return }
        trackedBook = book
        let timing = model.listening.timing
        guard timing.hasTiming(book) else { return }
        Task.detached(priority: .utility) { timing.preload(book) }
    }

    private func apply(_ state: State, previous: State?) {
        if state.isActive && state.isPlaying {
            ticker.start(foreground: Self.appIsActive)
        } else {
            ticker.stop()
        }
        if previous?.isActive == true && !state.isActive {
            deactivateSession()
        }
        updateScreenAwake()
        nowPlaying.refresh(output: output)
        if state.isActive { scheduleNextTrackPreparation() } else { prepareTask?.cancel() }
    }

    #if DEBUG
    private var lastDebugLog = Date.distantPast
    #endif

    private func tick() {
        listening.tick()
        #if DEBUG
        // Once a second: proof that the player clock and the spoken word advance.
        if Date.now.timeIntervalSince(lastDebugLog) >= 1 {
            lastDebugLog = .now
            let verse = listening.currentVerse.map { "\($0.book) \($0.chapter):\($0.verse)" } ?? "-"
            let word = listening.currentWord.map(String.init) ?? "-"
            log.debug("tick t=\(self.output.currentMs, privacy: .public)ms rate=\(self.listening.rate, privacy: .public) verse=\(verse, privacy: .public) word=\(word, privacy: .public)")
        }
        #endif
        // RootView also writes the idle timer when the app becomes active; keep ours in force.
        if holdsScreenAwake, !UIApplication.shared.isIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    /// Decodes the following track a moment after a track starts, so the move between them has
    /// no wait and the work does not land on the same frame as a page turn.
    private func scheduleNextTrackPreparation() {
        guard let verse = listening.currentVerse else { return }
        let timing = listening.timing
        prepareTask?.cancel()
        prepareTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            // On a book's last track the next track is in the next book, whose timing file may
            // still need decoding: keep that off the main actor.
            let file = await Task.detached(priority: .utility) { () -> String? in
                guard let location = timing.locate(verse), let nextID = timing.track(after: location.track) else { return nil }
                return timing.track(nextID)?.file
            }.value
            guard let file, !Task.isCancelled, let self, self.listening.isActive else { return }
            self.output.prepare(file: file)
        }
    }

    // MARK: Audio session

    private func configureSession() {
        do {
            // Long-form audio: the narration goes where the system sends long listening (music,
            // podcasts), and AirPlay 2 speakers and Apple TVs are offered for it.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        } catch {
            log.error("Audio session category failed: \(error.localizedDescription, privacy: .public)")
        }
    }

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
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            log.error("Audio session deactivation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: System events

    private func observeSystem() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        if #available(iOS 27.0, *) {
            // iOS 27 splits an interruption into "the session went inactive" and, later, "the
            // system recommends resuming".
            observers.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: .main) { [weak self] note in
                let context = note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                let bySystem = context.map { $0.source == .system || $0.interruptionContext != nil } ?? true
                MainActor.assumeIsolated { self?.sessionWentInactive(bySystem: bySystem) }
            })
            observers.append(center.addObserver(forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: .main) { [weak self] note in
                let context = note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                let shouldResume = context?.recommendation == .shouldResume
                MainActor.assumeIsolated { self?.interruptionEnded(shouldResume: shouldResume) }
            })
        } else {
            // iOS 26: the one interruption notification carries both halves.
            observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
                MainActor.assumeIsolated {
                    switch type {
                    case .began: self?.sessionWentInactive(bySystem: true)
                    case .ended: self?.interruptionEnded(shouldResume: options.contains(.shouldResume))
                    default: break
                    }
                }
            })
        }
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated { self?.routeChanged(reason) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mediaServicesReset() }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appStateChanged() }
        })
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appStateChanged(active: false) }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appStateChanged(active: false) }
        })
    }

    /// Another app, a call or the system took the audio: the player is already silent.
    private func sessionWentInactive(bySystem: Bool) {
        sessionActive = false
        guard bySystem else { return }
        output.noteSystemPaused()
        resumeAfterInterruption = listening.isActive && listening.isPlaying
        if listening.isPlaying { listening.pause() }
    }

    private func interruptionEnded(shouldResume: Bool) {
        let resume = resumeAfterInterruption && shouldResume && listening.isActive && !listening.isPlaying
        resumeAfterInterruption = false
        if resume { listening.resume() }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        // Headphones unplugged or a Bluetooth device gone: never carry on out loud.
        guard reason == .oldDeviceUnavailable, listening.isPlaying else { return }
        listening.pause()
    }

    private func mediaServicesReset() {
        log.notice("Media services were reset; rebuilding the player")
        sessionActive = false
        resumeAfterInterruption = false
        configureSession()
        // The dead players are dropped unread: one that reports 0 would move the place to the
        // start of the chapter and save it there. The model then pauses and loads its track
        // again at the place it last saved, or, if the file will not open now, forgets it so
        // the next Play loads it.
        output.discardPlayers()
        listening.audioOutputWasReset()
        nowPlaying.installCommands()
        nowPlaying.refresh(output: output)
    }

    private func appStateChanged(active: Bool? = nil) {
        let active = active ?? Self.appIsActive
        if listening.isActive && listening.isPlaying { ticker.start(foreground: active) }
        if active { listening.tick() }
        updateScreenAwake(appActive: active)
    }

    // MARK: Screen awake

    /// Keeps the screen on while a session plays with the app in front; afterwards puts back
    /// what the reading setting asks for.
    private func updateScreenAwake(appActive: Bool? = nil) {
        let active = appActive ?? Self.appIsActive
        let want = active && listening.isActive && listening.isPlaying
        guard want != holdsScreenAwake else { return }
        holdsScreenAwake = want
        UIApplication.shared.isIdleTimerDisabled = want || (active && model.settings.keepScreenOn)
    }

    private static var appIsActive: Bool { UIApplication.shared.applicationState == .active }

    /// The pack downloader when the narration is a download.
    private static func packFetcher(for source: NarrationSource) -> (any NarrationFetching)? {
        source == .download ? AssetPackFetcher() : nil
    }
}

// MARK: - Ticker

/// Calls `onTick` while playing: from a display link in front (smooth word marking, capped at
/// 30 Hz), from a plain timer in the background, where display links do not run.
final class ListeningTicker {
    var onTick: (() -> Void)?

    private var displayLink: CADisplayLink?
    private var timer: Timer?
    private static let backgroundInterval: TimeInterval = 0.25

    func start(foreground: Bool) {
        if foreground {
            timer?.invalidate()
            timer = nil
            guard displayLink == nil else { return }
            let link = CADisplayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.step))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
            guard timer == nil else { return }
            let timer = Timer(timeInterval: Self.backgroundInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.onTick?() }
            }
            timer.tolerance = 0.05
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        timer?.invalidate()
        timer = nil
    }

    fileprivate func step() { onTick?() }
}

/// The display link retains its target; this keeps it from retaining the ticker.
private final class DisplayLinkTarget: NSObject {
    weak var ticker: ListeningTicker?
    init(_ ticker: ListeningTicker) { self.ticker = ticker }
    @objc func step() { ticker?.step() }
}
