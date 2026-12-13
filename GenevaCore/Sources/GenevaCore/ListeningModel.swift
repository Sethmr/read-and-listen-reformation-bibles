import Foundation
import Observation

/// The audio output. The app implements it with AVFoundation; tests use a fake. One track
/// (one audio file of the voice pack) is loaded at a time.
@MainActor
public protocol AudioPlaying: AnyObject {
    /// Loads `<file>.m4a` (name without extension) at time 0, paused. Returns false when the
    /// file is missing or cannot be opened; the player then has nothing loaded.
    func load(file: String) -> Bool
    /// Starts playing, or carries on. Returns false when no sound started (nothing is loaded,
    /// or the system refused, as it does during a phone call); the player is then not playing.
    @discardableResult func play() -> Bool
    func pause()
    /// Seeks the loaded track. Does not change whether it is playing.
    func seek(toMs ms: Int)
    /// Playback speed, pitch kept. Must not start playback while paused.
    func setRate(_ rate: Double)
    /// Current time in the loaded track, ms.
    var currentMs: Int { get }
    var isPlaying: Bool { get }
    /// Called when the loaded track plays to its end. `ListeningModel.attach` sets it.
    var onTrackFinished: (@MainActor () -> Void)? { get set }
}

/// Space the player bar takes at the bottom of the window. The reader subtracts it from its
/// page area while `listening.isActive`; the bar is laid out inside it.
public enum PlayerBarMetrics {
    public static let height: Double = 64
}

public enum SleepTimer: Equatable, Sendable, Hashable {
    case off
    /// Pause when the chapter being read changes.
    case endOfChapter
    /// Pause at this time.
    case until(Date)
}

/// Where listening last was: saved with the reading state and used to resume after a relaunch.
public struct ListeningPosition: Codable, Equatable, Sendable {
    public var verse: VerseRef
    /// Time in the verse's track, ms.
    public var ms: Int
    public var rate: Double?
    /// The plan's day being listened to, so play after a relaunch carries on through it.
    public var queue: ListeningQueue?

    public init(verse: VerseRef, ms: Int, rate: Double? = nil, queue: ListeningQueue? = nil) {
        self.verse = verse
        self.ms = ms
        self.rate = rate
        self.queue = queue
    }

    enum CodingKeys: String, CodingKey { case verse, ms, rate, queue }

    /// A queue that does not read (another version's) costs the queue, not the place.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verse = try c.decode(VerseRef.self, forKey: .verse)
        ms = try c.decode(Int.self, forKey: .ms)
        rate = try? c.decodeIfPresent(Double.self, forKey: .rate)
        queue = (try? c.decodeIfPresent(ListeningQueue.self, forKey: .queue)) ?? nil
    }
}

public enum ListeningProblem: Equatable, Sendable {
    /// No audio output attached, or no voice pack bundled.
    case unavailable
    /// The book has no voice.
    case noVoice(book: String)
    /// The track's audio file is missing.
    case missingAudio(file: String)
    /// The book's narration is a download that is not on the device yet.
    case notDownloaded(book: String)
    /// The player would not start (a call or another app is holding the sound).
    case couldNotPlay

    /// Plain text for the interface.
    public var message: String {
        switch self {
        case .unavailable: phrase("Listening is not available.")
        case .noVoice: phrase("This book has no recording.")
        case .missingAudio: phrase("The recording for this passage is missing.")
        case .notDownloaded: phrase("The narration of this book has not been downloaded yet.")
        case .couldNotPlay: phrase("Could not start playing. Try again when other audio has stopped.")
        }
    }
}

/// Lock screen and Control Centre details.
public struct NowPlayingInfo: Equatable, Sendable {
    /// "Genesis 1"; while a plan's day plays, the part being heard ("Psalm 119:1–24").
    public let title: String
    /// "Geneva Bible, 1599"
    public let album: String
    /// While a plan's day plays: its name ("M'Cheyne's calendar, December 9"), which part is
    /// being heard (0-based) and how many there are.
    public var queueTitle: String? = nil
    public var queueIndex: Int? = nil
    public var queueCount: Int? = nil
    public let elapsedMs: Int
    public let durationMs: Int
    public let rate: Double
    public let isPlaying: Bool
}

/// All listening state and logic. Owned by `AppModel` as `model.listening`. The app attaches an
/// `AudioPlaying` and calls `tick()` many times a second while a session is active; nothing
/// here reads a clock except through `now` (the sleep timer and the save debounce).
@MainActor @Observable
public final class ListeningModel {
    public static let rates: [Double] = [0.75, 1, 1.25, 1.5, 1.75, 2]
    public static let sleepTimerMinutes: [Int] = [15, 30, 60]
    /// While playing, the position is saved at most this often.
    public static let saveInterval: TimeInterval = 5
    /// "Previous chapter" restarts the current chapter when more than this far into it.
    public static let restartChapterThresholdMs = 3000

    public let store: BibleStore
    public let timing: TimingStore

    /// A session is open: the player bar shows.
    public private(set) var isActive = false
    public private(set) var isPlaying = false
    /// The verse being read (or paused on). nil when no session is open.
    public private(set) var currentVerse: VerseRef?
    /// The word being spoken (0-based, the text split on single spaces), nil between verses.
    public private(set) var currentWord: Int?
    public private(set) var rate: Double = 1
    /// The page follows the audio.
    public private(set) var following = false
    public private(set) var sleepTimer: SleepTimer = .off
    /// The minutes the running timer was set for (one of `sleepTimerMinutes` when chosen from
    /// the menu), so the menu can mark that choice. nil when the timer is off, set to the end
    /// of the chapter, or set to a time directly.
    public var activeSleepMinutes: Int? {
        if case .until = sleepTimer { chosenSleepMinutes } else { nil }
    }
    /// Bumped whenever the reader must bring `currentVerse` on screen now (start, resume,
    /// "Back to the reading", a skip or chapter jump while following).
    public private(set) var followToken = 0
    /// The last thing that went wrong, for the interface. Cleared by a successful start or play.
    public private(set) var problem: ListeningProblem?
    /// Where listening last was (saved, survives a relaunch). nil if never listened.
    public private(set) var resumePoint: ListeningPosition?
    /// Bumped when the lock screen details change other than by time passing (start, play,
    /// pause, seek, skip, new track, rate).
    public private(set) var nowPlayingRevision = 0
    public private(set) var player: (any AudioPlaying)?
    private var chosenSleepMinutes: Int?
    /// A plan's day being listened to, or nil for ordinary listening. While it is set the
    /// narration plays its entries one after another, next and previous move between them, and
    /// it ends, paused, after the last (see `ListeningQueue`).
    public private(set) var queue: ListeningQueue?

    /// Listening can be offered at all: a player is attached and a voice is bundled.
    public var isAvailable: Bool { player != nil && timing.isAvailable }

    /// AppModel sets this to write the reading state (which carries `savedPosition`).
    @ObservationIgnored var onSaveRequest: (() -> Void)?
    /// AppModel sets these for the rating prompt. The first is called with a chapter the
    /// narration played to the end of, running on into the next (not after a skip or a seek);
    /// the second when a session is closed.
    @ObservationIgnored var onChapterHeard: ((ChapterRef) -> Void)?
    @ObservationIgnored var onSessionEnded: (() -> Void)?
    /// Called with the queue standing on an entry the narration has just played to its end
    /// (not after a skip or a seek past it). `queue` is still set when it is called.
    @ObservationIgnored var onQueueEntryHeard: ((ListeningQueue) -> Void)?
    /// Whether the audio file of a track (name without extension) is there to play. The app
    /// sets it beside `attach`, from the same place its player opens files; until then every
    /// file counts as present.
    @ObservationIgnored public var audioFileAvailable: @MainActor (String) -> Bool = { _ in true }
    /// Whether a book's narration is on the device. The app sets it when the narration is a
    /// download (`Narration`); a track of a book that is not there fails with `.notDownloaded`.
    @ObservationIgnored public var bookOnDevice: @MainActor (String) -> Bool = { _ in true }
    /// Called when listening reached a book that is not downloaded (AppModel offers the download).
    @ObservationIgnored var onNotDownloaded: ((String) -> Void)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var track: VoiceTrack?
    @ObservationIgnored private var loadedFile: String?
    @ObservationIgnored private var lastSave: Date?
    /// Played past the last verse of the voice; play restarts that verse.
    @ObservationIgnored private var reachedEnd = false
    /// Index in `track` of the verse the audio was last put at the start of. `position` stays
    /// on the verse before through the short silence that leads into a verse, which is right
    /// while the reading runs on but not after a jump: the place stands on this verse, with no
    /// word, until its first word is spoken or the audio is moved again.
    @ObservationIgnored private var standingAt: Int?

    public init(store: BibleStore, timing: TimingStore, resumeFrom saved: ListeningPosition? = nil,
                now: @escaping () -> Date = Date.init) {
        self.store = store
        self.timing = timing
        self.now = now
        resumePoint = saved
        if let r = saved?.rate { rate = Self.snapRate(r) }
    }

    /// Connects the audio output. Call once at launch.
    public func attach(_ player: any AudioPlaying) {
        self.player = player
        player.onTrackFinished = { [weak self] in self?.trackDidFinish() }
        player.setRate(rate)
    }

    /// True when "Listen from here" can be offered for this verse: the verse is in the voice
    /// and the audio file of its track is there. Reads the book's timing file the first time
    /// it is asked about a book.
    public func canListen(at ref: VerseRef) -> Bool {
        guard isAvailable, timing.hasTiming(ref.book), bookOnDevice(ref.book),
              let location = timing.locate(store.resolve(ref)) else {
            return false
        }
        return audioFileAvailable(location.file)
    }

    /// The place to save: the live position in a session, else `resumePoint` with the current
    /// rate (a speed chosen with no session open must survive a relaunch too).
    public var savedPosition: ListeningPosition? {
        guard isActive, let verse = currentVerse else {
            return resumePoint.map { ListeningPosition(verse: $0.verse, ms: $0.ms, rate: rate, queue: $0.queue) }
        }
        let ms = (loadedFile == track?.file ? player?.currentMs : nil) ?? timing.locate(verse).map { seekPoint($0) } ?? 0
        return ListeningPosition(verse: verse, ms: ms, rate: rate, queue: queue)
    }

    public var nowPlaying: NowPlayingInfo? {
        guard isActive, let verse = currentVerse, let track else { return nil }
        var info = NowPlayingInfo(title: queue?.current.title ?? store.format(verse.chapterRef), album: store.edition,
                                  elapsedMs: player?.currentMs ?? 0, durationMs: track.durationMs,
                                  rate: rate, isPlaying: isPlaying)
        if let queue {
            info.queueTitle = queue.title
            info.queueIndex = queue.index
            info.queueCount = queue.entries.count
        }
        return info
    }

    // MARK: Intents

    /// Opens a session at the start of a verse and plays; the page follows. Moves the audio
    /// there if a session is already open. Returns false (and sets `problem`) when the verse
    /// cannot be played.
    @discardableResult
    public func start(at ref: VerseRef) -> Bool {
        leaveQueue()
        return open(at: store.resolve(ref), ms: nil)
    }

    /// As `start(at:)`, but from a word of the verse (0-based, the text split on single
    /// spaces): the play button uses it when the page begins in the middle of a verse, so the
    /// audio starts on the page rather than on the one before. The first word, or an unknown
    /// one, starts the verse as `start(at:)` does.
    @discardableResult
    public func start(at ref: VerseRef, word: Int?) -> Bool {
        let verse = store.resolve(ref)
        leaveQueue()
        return open(at: verse, ms: word.flatMap { $0 > 0 ? timing.wordStartMs(verse, word: $0) : nil })
    }

    /// Plays a plan's day (`queue`), from the start of `queue.current` or, when `from` is a
    /// saved place inside that entry, from there. Moves the audio if a session is open. Returns
    /// false (and sets `problem`) when it cannot play; the queue is then not kept.
    @discardableResult
    public func start(queue: ListeningQueue, from saved: ListeningPosition? = nil) -> Bool {
        var queue = queue
        var verse = entryStart(queue.current) ?? queue.current.first
        var ms: Int?
        if let saved, let i = queue.entryIndex(of: saved.verse), canListen(at: saved.verse) {
            queue.index = i
            verse = saved.verse
            ms = saved.ms
        }
        // Prefer a playable part. Offer a download only if none of the remaining parts can play.
        var missingBook: String?
        let playable = queue.entries.indices.dropFirst(queue.index).first { index in
            guard let start = entryStart(queue.entries[index]) else { return false }
            if canListen(at: start) { return true }
            if missingBook == nil && !bookOnDevice(start.book) { missingBook = start.book }
            return false
        }
        guard let playable else {
            if !isAvailable {
                problem = .unavailable
            } else if let missingBook {
                problem = .notDownloaded(book: missingBook)
                onNotDownloaded?(missingBook)
            } else {
                problem = .noVoice(book: queue.current.first.book)
            }
            return false
        }
        if playable != queue.index {
            queue.index = playable
            verse = entryStart(queue.current) ?? queue.current.first
            ms = nil
        }
        let before = self.queue
        self.queue = queue
        guard open(at: verse, ms: ms) || isActive else {
            self.queue = before
            return false
        }
        return isPlaying
    }

    /// Play from where it is paused, or, with no session open, from `resumePoint`. Returns
    /// false when there is nothing to resume (then call `start(at:)`) or it cannot play; when
    /// it cannot play, `problem` says why and `isPlaying` stays false.
    @discardableResult
    public func resume() -> Bool {
        guard isActive else {
            guard let point = resumePoint else { return false }
            queue = point.queue.flatMap { saved in saved.entryIndex(of: point.verse).map(saved.at) }
            let started = open(at: point.verse, ms: point.ms)
            if !isActive { queue = nil }
            return started
        }
        guard let player, let track, let verse = currentVerse else { return false }
        // A timer that ran out while paused would otherwise pause again on the first tick.
        if case .until(let deadline) = sleepTimer, now() >= deadline { sleepTimer = .off }
        var moved = false
        if loadedFile != track.file || reachedEnd {
            // After the end of the voice, play says the last verse again. A track that has to
            // be loaded again starts at the verse it stands on.
            let location = timing.locate(verse)
            let ms = reachedEnd ? (location?.startMs ?? 0) : (location.map { seekPoint($0) } ?? 0)
            reachedEnd = false
            guard load(track) else { return false }
            player.seek(toMs: ms)
            standingAt = location?.verseIndex
            moved = true
        }
        guard player.play() else {
            playFailed()
            return false
        }
        problem = nil
        setPlaying(true)
        if moved { save(immediately: true) }
        return true
    }

    /// Pauses and keeps the verse and word, so play carries on from the same word.
    public func pause() {
        guard isActive, let player else { return }
        player.pause()
        // At the end of the voice the player has rewound; the mark stays on the last word.
        if loadedFile == track?.file, !reachedEnd { updateSpoken(atMs: player.currentMs, applySleepTimer: false) }
        setPlaying(false)
        save(immediately: true)
    }

    public func togglePlay() {
        if isPlaying { pause() } else { resume() }
    }

    /// Back (-1) or forward (+1) by verses, crossing tracks and books. Back at the first verse
    /// restarts it; forward at the last verse does nothing.
    public func skipVerse(_ delta: Int) {
        guard isActive, let current = currentVerse, delta != 0 else { return }
        if let queue {
            skipVerseInQueue(queue, from: current, by: delta)
            return
        }
        var target = current
        for _ in 0..<abs(delta) {
            guard let next = delta > 0 ? timing.verse(after: target) : timing.verse(before: target) else { break }
            target = next
        }
        if target == current, delta > 0 { return }
        jump(to: target)
    }

    /// Within a plan's day a verse skip stays in it: past the end of a part it goes to the start
    /// of the next, before the start to the last verse of the one before.
    private func skipVerseInQueue(_ queue: ListeningQueue, from current: VerseRef, by delta: Int) {
        var queue = queue
        var target = current
        for _ in 0..<abs(delta) {
            let entry = queue.current
            if delta > 0 {
                if let next = timing.verse(after: target), entry.contains(next) {
                    target = next
                } else if queue.hasNext {
                    queue.index += 1
                    target = entryStart(queue.current) ?? queue.current.first
                } else {
                    break
                }
            } else {
                if let previous = timing.verse(before: target), entry.contains(previous) {
                    target = previous
                } else if queue.hasPrevious {
                    queue.index -= 1
                    target = lastTimedVerse(of: queue.current) ?? queue.current.first
                } else {
                    break
                }
            }
        }
        if target == current, delta > 0 { return }
        self.queue = queue
        jump(to: target)
    }

    /// The last verse of an entry that the voice reads (a verse may have no recording).
    private func lastTimedVerse(of entry: ListeningQueue.Entry) -> VerseRef? {
        var verse = entry.last
        while timing.locate(verse) == nil {
            guard verse.verse > entry.first.verse else { return nil }
            verse = VerseRef(book: verse.book, chapter: verse.chapter, verse: verse.verse - 1)
        }
        return verse
    }

    /// The first verse of the next chapter (lock screen "next").
    public func nextChapter() {
        guard isActive, let current = currentVerse else { return }
        if var queue {
            // In a plan's day: the start of its next part; after the last there is nothing.
            guard queue.hasNext else { return }
            queue.index += 1
            self.queue = queue
            jump(to: entryStart(queue.current) ?? queue.current.first)
            return
        }
        guard let target = timing.nextChapterStart(after: current) else { return }
        jump(to: target)
    }

    /// Whether `nextChapter()` goes anywhere (the lock screen's next button).
    public var canGoToNext: Bool {
        guard isActive, let current = currentVerse else { return false }
        if let queue { return queue.hasNext }
        return timing.nextChapterStart(after: current) != nil
    }

    /// Back to the start of this chapter, or to the previous chapter when already within
    /// `restartChapterThresholdMs` of its start (lock screen "previous").
    public func previousChapter() {
        guard isActive, let current = currentVerse else { return }
        if var queue {
            // In a plan's day: the start of this part, or of the part before when already at
            // its start.
            let start = entryStart(queue.current) ?? queue.current.first
            if queue.hasPrevious, current == start, let startMs = timing.locate(start)?.startMs,
               (player?.currentMs ?? 0) - startMs <= Self.restartChapterThresholdMs {
                queue.index -= 1
            }
            self.queue = queue
            jump(to: entryStart(queue.current) ?? queue.current.first)
            return
        }
        guard let start = timing.chapterStart(containing: current) else { return }
        var target = start
        if current == start, let startMs = timing.locate(start)?.startMs,
           (player?.currentMs ?? 0) - startMs <= Self.restartChapterThresholdMs {
            target = timing.previousChapterStart(before: start) ?? start
        }
        jump(to: target)
    }

    /// Seeks within the current track (the lock screen scrubber).
    public func seek(toTrackMs ms: Int) {
        guard isActive, let player, let track, loadedFile == track.file else { return }
        let ms = min(max(ms, 0), track.durationMs)
        reachedEnd = false
        standingAt = nil
        player.seek(toMs: ms)
        updateSpoken(atMs: ms, applySleepTimer: false)
        // A seek out of the plan's day leaves it; ordinary listening goes on from there.
        if let queue, let verse = currentVerse {
            if let i = queue.entryIndex(of: verse) {
                if i != queue.index { self.queue = queue.at(i) }
            } else {
                self.queue = nil
            }
        }
        if following { followToken &+= 1 }
        nowPlayingRevision &+= 1
        // Saved at once, playing or not: `audioOutputWasReset` goes back to the saved place.
        save(immediately: true)
    }

    /// Snaps to the nearest of `rates`.
    public func setRate(_ newRate: Double) {
        let snapped = Self.snapRate(newRate)
        guard snapped != rate else { return }
        rate = snapped
        player?.setRate(snapped)
        nowPlayingRevision &+= 1
        save(immediately: true)
    }

    public func setSleepTimer(_ timer: SleepTimer) {
        sleepTimer = timer
        chosenSleepMinutes = nil
    }

    public func setSleepTimer(minutes: Int) {
        sleepTimer = .until(now().addingTimeInterval(TimeInterval(minutes * 60)))
        chosenSleepMinutes = minutes
    }

    /// Time left on a `.until` sleep timer, else nil.
    public var sleepTimeRemaining: TimeInterval? {
        guard case .until(let deadline) = sleepTimer else { return nil }
        return max(deadline.timeIntervalSince(now()), 0)
    }

    /// Ends the session (the bar closes). The place is kept in `resumePoint`.
    public func stop() {
        guard isActive else { return }
        resumePoint = savedPosition
        queue = nil
        player?.pause()
        isActive = false
        setPlaying(false)
        currentVerse = nil
        currentWord = nil
        following = false
        sleepTimer = .off
        reachedEnd = false
        standingAt = nil
        nowPlayingRevision &+= 1
        lastSave = now()
        onSaveRequest?()
        onSessionEnded?()
    }

    /// The reader calls this when the person turns a page by hand during a session.
    public func stopFollowing() {
        guard isActive, following else { return }
        following = false
    }

    /// "Back to the reading": show the spoken verse and follow again.
    public func returnToReading() {
        guard isActive else { return }
        following = true
        followToken &+= 1
    }

    /// The audio output lost its players (the system's media services restarted) and has
    /// dropped them. Pauses the session and loads its track again at the place last saved. The
    /// output's clock is not read: a dead player may report any time, and 0 would move the
    /// place to the start of the chapter and save it there. A pause, a skip and a seek save at
    /// once, and while playing the saved place is a few seconds old at most. If the track
    /// cannot be loaded now, `problem` says so and the next play loads it.
    public func audioOutputWasReset() {
        loadedFile = nil
        guard isActive, let player, let track else { return }
        var ms = 0
        if let saved = resumePoint, timing.locate(saved.verse)?.track == track.id {
            ms = min(max(saved.ms, 0), track.durationMs)
        } else if let location = currentVerse.flatMap({ timing.locate($0) }) {
            ms = seekPoint(location)
        }
        setPlaying(false)
        // A failed load leaves `loadedFile` nil and the saved place as it was.
        guard load(track) else { return }
        player.seek(toMs: ms)
        // After the end of the voice the mark stays on the last word.
        if !reachedEnd { updateSpoken(atMs: ms, applySleepTimer: false) }
        nowPlayingRevision &+= 1
        save(immediately: true)
    }

    // MARK: Tick

    /// Call many times a second while `isActive` (a display link or a periodic time observer).
    /// Reads the player's time, moves the verse and word, rolls over to the next track, applies
    /// the sleep timer and saves the place now and then.
    public func tick() {
        guard isActive, let player, let track, loadedFile == track.file else { return }
        let ms = player.currentMs
        if isPlaying, ms >= track.durationMs {
            trackDidFinish()
            return
        }
        if isPlaying, queueEntryEnded(atMs: ms, in: track) {
            finishQueueEntry()
            return
        }
        updateSpoken(atMs: ms, applySleepTimer: isPlaying)
        if isPlaying, case .until(let deadline) = sleepTimer, now() >= deadline {
            sleepTimer = .off
            pause()
            return
        }
        if isPlaying { save(immediately: false) }
    }

    /// The loaded track played to its end: carry on with the next one.
    func trackDidFinish() {
        guard isActive, isPlaying, let player, let track else { return }
        let finishedChapter = currentVerse?.chapterRef
        // In a plan's day, a part that ends in this track is over: go to the next part.
        if let queue, let last = lastTimedVerse(of: queue.current), timing.locate(last)?.track == track.id {
            finishQueueEntry()
            return
        }
        guard let nextID = timing.track(after: track.id), let next = timing.track(nextID), let first = next.firstVerse else {
            // After Revelation 22: stop on the last word, ready to replay the last verse.
            player.pause()
            if let last = track.lastVerse {
                setSpoken(last, word: track.verses.last.flatMap { $0.wordCount > 0 ? $0.wordCount - 1 : nil })
            }
            reachedEnd = true
            standingAt = nil
            setPlaying(false)
            if let finishedChapter { onChapterHeard?(finishedChapter) }
            save(immediately: true)
            return
        }
        // A track starts with its heading; nothing comes before its first verse to stand off.
        standingAt = nil
        guard load(next) else {
            // Stand at the start of the track that could not load, so play tries it again.
            self.track = next
            setSpoken(first, word: nil)
            setPlaying(false)
            save(immediately: true)
            return
        }
        player.seek(toMs: 0)
        setSpoken(first, word: nil)
        nowPlayingRevision &+= 1
        if let finishedChapter, first.chapterRef != finishedChapter { onChapterHeard?(finishedChapter) }
        if sleepTimer == .endOfChapter, first.chapterRef != finishedChapter {
            sleepTimer = .off
            player.pause()
            setPlaying(false)
            save(immediately: true)
        } else if player.play() {
            save(immediately: false)
        } else {
            playFailed()
            save(immediately: true)
        }
        preloadNextBook(after: next)
    }

    // MARK: A plan's day

    /// Ordinary listening from here on.
    private func leaveQueue() {
        if queue != nil {
            queue = nil
            nowPlayingRevision &+= 1
        }
    }

    /// Whether the narration, playing on at `ms`, has passed the end of the queue's current
    /// entry: the next verse's lead-in has begun. An entry that ends with its track ends in
    /// `trackDidFinish` instead.
    private func queueEntryEnded(atMs ms: Int, in track: VoiceTrack) -> Bool {
        guard let queue, let last = lastTimedVerse(of: queue.current),
              let location = timing.locate(last), location.track == track.id,
              let after = track.verses[safe: location.verseIndex + 1] else { return false }
        // Only while the place is in the entry (a seek out of it leaves the queue).
        guard let verse = currentVerse, queue.current.contains(verse) || verse == track.ref(at: location.verseIndex + 1) else { return false }
        return after.startMs <= ms
    }

    /// The current entry was heard to its end: tick it, then play the next, or, after the last,
    /// pause at what follows and leave the queue.
    private func finishQueueEntry() {
        guard let queue else { return }
        let entry = queue.current
        onQueueEntryHeard?(queue)
        // A whole chapter heard out counts for the rating prompt as any chapter does.
        if entry.wholeChapter { onChapterHeard?(entry.chapter) }
        guard queue.hasNext else {
            self.queue = nil
            let after = lastTimedVerse(of: entry).flatMap { timing.verse(after: $0) }
            if let after {
                // Paused first, so the move to what follows makes no sound.
                player?.pause()
                setPlaying(false)
                jump(to: after)
            } else {
                // The day ended with the last verse of the voice.
                player?.pause()
                reachedEnd = true
                standingAt = nil
                setPlaying(false)
                nowPlayingRevision &+= 1
                save(immediately: true)
            }
            return
        }
        // The next part that has a recording; one without is passed over.
        var next = queue.at(queue.index + 1)
        while entryStart(next.current).map(canListen(at:)) != true, next.hasNext { next = next.at(next.index + 1) }
        self.queue = next
        jump(to: entryStart(next.current) ?? next.current.first)
        if sleepTimer == .endOfChapter {
            // The timer set for the end of the chapter stops between the parts.
            sleepTimer = .off
            pause()
        }
    }

    /// Whether any part of `queue` can be listened to here.
    public func canListen(to queue: ListeningQueue) -> Bool {
        queue.entries.contains { entryStart($0).map(canListen(at:)) == true }
    }

    /// The first verse of an entry that the voice reads.
    private func entryStart(_ entry: ListeningQueue.Entry) -> VerseRef? {
        var verse = entry.first
        while timing.locate(verse) == nil {
            guard verse.verse < entry.last.verse else { return nil }
            verse = VerseRef(book: verse.book, chapter: verse.chapter, verse: verse.verse + 1)
        }
        return verse
    }

    // MARK: Internals

    private func open(at ref: VerseRef, ms: Int?) -> Bool {
        guard let player, timing.isAvailable else {
            problem = .unavailable
            return false
        }
        guard let location = timing.locate(ref), let track = timing.track(location.track) else {
            problem = .noVoice(book: ref.book)
            return false
        }
        guard load(track) else {
            if isActive { setPlaying(false) }
            return false
        }
        // A saved time is used only if it still falls in that verse (for a track's first
        // verse, that takes in the heading before it).
        let startMs = seekPoint(location)
        var seekMs = startMs
        if let ms, ms >= startMs, ms < track.durationMs,
           timing.position(in: track.id, atMs: ms)?.verse == ref {
            seekMs = ms
        }
        player.seek(toMs: seekMs)
        let started = player.play()
        guard started || isActive else {
            // Nothing was open and no sound started: stay closed and say why.
            problem = .couldNotPlay
            return false
        }
        // With a session already open the place still moves; it waits there, paused.
        isActive = true
        problem = started ? nil : .couldNotPlay
        reachedEnd = false
        if seekMs == startMs {
            standingAt = location.verseIndex
            setSpoken(ref, word: nil)
        } else {
            standingAt = nil
            setSpoken(ref, word: timing.position(in: track.id, atMs: seekMs)?.word)
        }
        following = true
        followToken &+= 1
        setPlaying(started)
        nowPlayingRevision &+= 1
        save(immediately: true)
        preloadNextBook(after: track)
        return started
    }

    private func jump(to ref: VerseRef) {
        guard let player, let location = timing.locate(ref), let track = timing.track(location.track) else { return }
        reachedEnd = false
        guard load(track) else {
            setPlaying(false)
            return
        }
        player.seek(toMs: seekPoint(location))
        problem = nil
        standingAt = location.verseIndex
        setSpoken(ref, word: nil)
        if isPlaying, !player.play() { playFailed() }
        if following { followToken &+= 1 }
        nowPlayingRevision &+= 1
        // Saved at once, playing or not: `audioOutputWasReset` goes back to the saved place.
        save(immediately: true)
        preloadNextBook(after: track)
    }

    /// Where the audio is put to start at a verse: the verse's seek point, or the very start
    /// of the track for the track's first verse, so the heading spoken before it ("Genesis,
    /// chapter 2.") is heard, as it is when one chapter runs on into the next.
    private func seekPoint(_ location: VerseLocation) -> Int {
        location.verseIndex == 0 ? 0 : location.startMs
    }

    /// The player would not start: show paused and say why. The next play that starts clears it.
    private func playFailed() {
        problem = .couldNotPlay
        setPlaying(false)
    }

    /// Makes `track` current and loads its file if it is not loaded.
    private func load(_ track: VoiceTrack) -> Bool {
        guard let player else { return false }
        if loadedFile != track.file {
            guard bookOnDevice(track.id.book) else {
                loadedFile = nil
                problem = .notDownloaded(book: track.id.book)
                onNotDownloaded?(track.id.book)
                return false
            }
            guard player.load(file: track.file) else {
                loadedFile = nil
                problem = .missingAudio(file: track.file)
                return false
            }
            loadedFile = track.file
            player.setRate(rate)
        }
        self.track = track
        return true
    }

    private func updateSpoken(atMs ms: Int, applySleepTimer: Bool) {
        guard let track, let spoken = timing.position(in: track.id, atMs: ms) else { return }
        var verseIndex = spoken.verseIndex
        var word = spoken.word
        if let standing = standingAt {
            if verseIndex < standing, standing < track.verses.count {
                // Still in the silence that leads into the verse the audio was put at.
                verseIndex = standing
                word = nil
            } else {
                standingAt = nil
            }
        }
        // A track may hold more than one chapter. The chapter ends where the next one's
        // lead-in starts, and the sleep timer must stop there, not on that chapter's first word.
        if applySleepTimer, sleepTimer == .endOfChapter, let next = track.verses[safe: verseIndex + 1],
           next.startMs <= ms, next.chapter != track.verses[verseIndex].chapter {
            verseIndex += 1
            word = nil
            standingAt = verseIndex
        }
        let verse = track.ref(at: verseIndex)
        let previousChapter = currentVerse?.chapterRef
        setSpoken(verse, word: word)
        // The lock screen names the chapter, and a track may hold more than one.
        if let previousChapter, verse.chapterRef != previousChapter { nowPlayingRevision &+= 1 }
        // `applySleepTimer` is true only for the tick while playing: the reading ran on into the
        // next chapter. A seek, or a pause that catches up, is not a chapter heard.
        if applySleepTimer, let previousChapter, verse.chapterRef != previousChapter,
           store.nextChapter(after: previousChapter) == verse.chapterRef {
            onChapterHeard?(previousChapter)
        }
        if applySleepTimer, sleepTimer == .endOfChapter, let previousChapter, verse.chapterRef != previousChapter {
            sleepTimer = .off
            pause()
        }
    }

    private func setSpoken(_ verse: VerseRef, word: Int?) {
        if currentVerse != verse { currentVerse = verse }
        if currentWord != word { currentWord = word }
    }

    private func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        isPlaying = playing
        nowPlayingRevision &+= 1
    }

    private func save(immediately: Bool) {
        let time = now()
        if !immediately, let lastSave, time.timeIntervalSince(lastSave) < Self.saveInterval { return }
        lastSave = time
        let position = savedPosition
        if position != resumePoint { resumePoint = position }
        onSaveRequest?()
    }

    /// Decodes the next book's timing off the main actor while its last track plays.
    private func preloadNextBook(after track: VoiceTrack) {
        guard timing.isLastTrackOfBook(track.id), let next = timing.nextBookWithTiming(after: track.id.book) else { return }
        let timing = timing
        Task.detached(priority: .utility) { timing.preload(next) }
    }

    private static func snapRate(_ value: Double) -> Double {
        rates.min { abs($0 - value) < abs($1 - value) } ?? 1
    }
}
