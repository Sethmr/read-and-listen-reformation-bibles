import Foundation
import Testing
@testable import GenevaCore

/// A player with no clock: the test sets `time` by hand.
@MainActor final class FakePlayer: AudioPlaying {
    var missing: Set<String> = []
    /// The system will not let sound start (a phone call, say).
    var refusesToPlay = false
    var loaded: String?
    var loads: [String] = []
    var time = 0
    var playing = false
    var rate: Double = 1
    var onTrackFinished: (@MainActor () -> Void)?

    func load(file: String) -> Bool {
        guard !missing.contains(file) else {
            loaded = nil
            return false
        }
        loaded = file
        loads.append(file)
        time = 0
        playing = false
        return true
    }
    @discardableResult func play() -> Bool {
        playing = loaded != nil && !refusesToPlay
        return playing
    }
    func pause() { playing = false }
    func seek(toMs ms: Int) { time = ms }
    func setRate(_ rate: Double) { self.rate = rate }
    var currentMs: Int { time }
    var isPlaying: Bool { playing }

    /// The track plays to its end and the player says so.
    func finish(at ms: Int) {
        time = ms
        playing = false
        onTrackFinished?()
    }

    /// The system's media services restarted: nothing is loaded any more, and the clock of a
    /// dead player reads 0.
    func loseEverything() {
        loaded = nil
        time = 0
        playing = false
    }
}

@MainActor final class ManualClock {
    var now = Date(timeIntervalSinceReferenceDate: 0)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor @Suite struct ListeningModelTests {
    let player = FakePlayer()
    let clock = ManualClock()

    func makeModel(store: BibleStore = Fixture.store, timing: TimingStore? = nil) -> ListeningModel {
        let clock = clock
        let model = ListeningModel(store: store, timing: timing ?? TimingStore(store: store), now: { clock.now })
        model.attach(player)
        return model
    }

    /// Sets the player's time and ticks.
    func play(_ model: ListeningModel, to ms: Int) {
        player.time = ms
        model.tick()
    }

    @Test func startMidChapter() {
        let model = makeModel()
        #expect(model.isAvailable && !model.isActive)
        #expect(model.start(at: ref("GEN", 1, 3)))
        #expect(model.isActive && model.isPlaying && model.following)
        #expect(model.followToken == 1)
        #expect(player.loaded == "GEN-001" && player.time == 15400 && player.playing)
        #expect(model.currentVerse == ref("GEN", 1, 3))
        #expect(model.currentWord == nil)
        #expect(model.problem == nil)
        #expect(model.nowPlaying?.title == "Genesis 1")
        #expect(model.nowPlaying?.durationMs == 37700)
        #expect(model.nowPlaying?.album == "Geneva Bible, 1599")
    }

    @Test func wordAndVerseAdvance() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 15600)
        #expect(model.currentWord == 0)
        play(model, to: 16050)
        #expect(model.currentWord == 1)
        play(model, to: 19950) // after the last word, before 1:4
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 10)
        play(model, to: 20400) // 1:4 has started, its first word has not: the mark stays put
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 10)
        play(model, to: 20599)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 10)
        play(model, to: 20600)
        #expect(model.currentVerse == ref("GEN", 1, 4) && model.currentWord == 0)
        play(model, to: 20700)
        #expect(model.currentWord == 0)
        #expect(model.followToken == 1) // following by time never bumps the token
    }

    @Test func pauseAndResumeOnTheSameWord() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 16100)
        model.pause()
        #expect(!model.isPlaying && !player.playing && model.isActive)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)
        model.tick()
        #expect(model.currentWord == 1)
        model.togglePlay()
        #expect(model.isPlaying && player.playing)
        #expect(player.time == 16100 && player.loads == ["GEN-001"])
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)
        model.togglePlay()
        #expect(!model.isPlaying)
    }

    @Test func verseSkipsAcrossChapterAndBook() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 5))
        model.skipVerse(1)
        #expect(model.currentVerse == ref("GEN", 2, 1))
        // The first verse of a track starts at the track's start, heading and all.
        #expect(player.loaded == "GEN-002" && player.time == 0 && player.playing)
        #expect(model.followToken == 2)
        model.skipVerse(-1)
        #expect(model.currentVerse == ref("GEN", 1, 5) && player.loaded == "GEN-001" && player.time == 27800)
        model.skipVerse(3)
        #expect(model.currentVerse == ref("GEN", 2, 4))

        model.start(at: ref("GEN", 50, 26))
        model.skipVerse(1)
        #expect(model.currentVerse == ref("EXO", 1, 1) && player.loaded == "EXO-001")
        model.skipVerse(-1)
        #expect(model.currentVerse == ref("GEN", 50, 26) && player.loaded == "GEN-050")

        // A skip while paused moves the place and stays paused.
        model.pause()
        model.skipVerse(1)
        #expect(model.currentVerse == ref("EXO", 1, 1) && !player.playing && !model.isPlaying)
    }

    @Test func skipsStopAtTheEndsOfTheBible() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 1))
        play(model, to: 3000)
        model.skipVerse(-1)
        #expect(model.currentVerse == ref("GEN", 1, 1) && player.time == 0)
        model.start(at: ref("REV", 22, 21))
        play(model, to: 9000)
        model.skipVerse(1)
        #expect(model.currentVerse == ref("REV", 22, 21) && player.time == 9000)
    }

    @Test func chapterButtons() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        model.nextChapter()
        #expect(model.currentVerse == ref("GEN", 2, 1) && player.loaded == "GEN-002")
        model.previousChapter() // at the chapter's start: the chapter before
        #expect(model.currentVerse == ref("GEN", 1, 1) && player.time == 0)
        model.nextChapter()
        player.time = 5000 // 4 s into 2:1 with no tick
        model.previousChapter() // well into the chapter: back to its start
        #expect(model.currentVerse == ref("GEN", 2, 1) && player.time == 0)
        model.start(at: ref("REV", 22, 20))
        model.nextChapter()
        #expect(model.currentVerse == ref("REV", 22, 20))
    }

    @Test func trackRolloverByTickAndByCallback() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 5))
        play(model, to: 37700)
        #expect(player.loaded == "GEN-002" && player.time == 0 && player.playing)
        #expect(model.currentVerse == ref("GEN", 2, 1) && model.isPlaying)
        model.start(at: ref("GEN", 50, 26))
        player.finish(at: 6890)
        #expect(player.loaded == "EXO-001" && player.playing)
        #expect(model.currentVerse == ref("EXO", 1, 1))
        // The rollover does not re-load when a stray tick follows.
        model.tick()
        #expect(player.loads.last == "EXO-001" && player.loads.count == 4)
    }

    @Test func stopsCleanlyAfterRevelation() {
        let model = makeModel()
        model.start(at: ref("REV", 22, 21))
        play(model, to: 13900)
        #expect(!model.isPlaying && !player.playing && model.isActive)
        #expect(model.currentVerse == ref("REV", 22, 21) && model.currentWord == 11)
        #expect(model.resumePoint?.verse == ref("REV", 22, 21))
        // Play again replays the last verse.
        #expect(model.resume())
        #expect(player.time == 8000 && player.playing)
    }

    @Test func rate() {
        let model = makeModel()
        #expect(model.rate == 1)
        model.setRate(1.5)
        #expect(model.rate == 1.5 && player.rate == 1.5)
        model.setRate(1.6)
        #expect(model.rate == 1.5)
        model.setRate(9)
        #expect(model.rate == 2)
        model.setRate(0.1)
        #expect(model.rate == 0.75)
        model.start(at: ref("GEN", 1, 1))
        player.rate = 1 // a player may reset its rate on a new file
        model.skipVerse(5)
        #expect(player.loaded == "GEN-002" && player.rate == 0.75)
        #expect(ListeningModel.rates == [0.75, 1, 1.25, 1.5, 1.75, 2])
    }

    @Test func sleepAtTheEndOfTheChapter() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 4))
        model.setSleepTimer(.endOfChapter)
        play(model, to: 30000)
        #expect(model.isPlaying)
        play(model, to: 37700)
        #expect(!model.isPlaying && !player.playing && model.isActive)
        #expect(model.currentVerse == ref("GEN", 2, 1) && player.loaded == "GEN-002" && player.time == 0)
        #expect(model.sleepTimer == .off)
        #expect(model.resume() && player.playing && player.time == 0)
    }

    @Test func sleepAtTheEndOfAChapterInsideATrack() {
        let timing = TimingStore(bookIDs: ["GEN"], timings: [
            BookTiming(id: "GEN", voice: "v", tracks: [TrackTiming(file: "GEN-ALL", ms: 9000, verses: [
                VerseTiming(chapter: 1, verse: 4, startMs: 0, wordTimes: [100, 200]),
                VerseTiming(chapter: 1, verse: 5, startMs: 1000, wordTimes: [1100, 1200]),
                VerseTiming(chapter: 2, verse: 1, startMs: 2000, wordTimes: [2100, 2200]),
            ])]),
        ])
        let model = makeModel(store: .sample, timing: timing)
        #expect(model.start(at: ref("GEN", 1, 4)))
        model.setSleepTimer(.endOfChapter)
        play(model, to: 1500)
        #expect(model.isPlaying && model.currentVerse == ref("GEN", 1, 5))
        play(model, to: 2050)
        #expect(!model.isPlaying && !player.playing)
        #expect(model.currentVerse == ref("GEN", 2, 1) && model.sleepTimer == .off)
    }

    @Test func sleepAtADeadline() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 1))
        model.setSleepTimer(minutes: 15)
        #expect(model.sleepTimeRemaining == 900)
        clock.advance(899)
        play(model, to: 2000)
        #expect(model.isPlaying)
        #expect(model.sleepTimeRemaining == 1)
        clock.advance(1)
        play(model, to: 2100)
        #expect(!model.isPlaying && !player.playing && model.sleepTimer == .off)
        #expect(model.sleepTimeRemaining == nil)
    }

    @Test func aTimerThatRanOutWhilePausedDoesNotStopPlay() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 1))
        model.setSleepTimer(minutes: 15)
        model.pause()
        clock.advance(1200)
        #expect(model.resume())
        #expect(model.sleepTimer == .off)
        play(model, to: 2000)
        #expect(model.isPlaying && player.playing)
    }

    @Test func startFromAWordOfTheVerse() {
        let model = makeModel()
        #expect(model.start(at: ref("GEN", 1, 3), word: 1))
        #expect(player.time > 15600 && player.time <= 16050 && model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)
        #expect(model.start(at: ref("GEN", 1, 3), word: 999))
        #expect(player.time == 15400 && model.currentWord == nil)
    }

    @Test func pauseAfterRevelationKeepsTheLastWord() {
        let model = makeModel()
        model.start(at: ref("REV", 22, 21))
        play(model, to: 13900)
        // The real player has rewound to 0 once the last track played out.
        player.time = 0
        model.pause()
        #expect(model.currentVerse == ref("REV", 22, 21) && model.currentWord == 11)
    }

    @Test func aNewChapterInsideATrackRefreshesTheLockScreen() {
        let timing = TimingStore(bookIDs: ["GEN"], timings: [
            BookTiming(id: "GEN", voice: "v", tracks: [TrackTiming(file: "GEN-ALL", ms: 9000, verses: [
                VerseTiming(chapter: 1, verse: 5, startMs: 0, wordTimes: [100, 200]),
                VerseTiming(chapter: 2, verse: 1, startMs: 2000, wordTimes: [2100, 2200]),
            ])]),
        ])
        let model = makeModel(store: .sample, timing: timing)
        #expect(model.start(at: ref("GEN", 1, 5)))
        let revision = model.nowPlayingRevision
        play(model, to: 150)
        #expect(model.nowPlayingRevision == revision)
        play(model, to: 2050) // the silence before 2:1's first word still belongs to 1:5
        #expect(model.nowPlayingRevision == revision && model.nowPlaying?.title == "Genesis 1")
        play(model, to: 2150)
        #expect(model.nowPlayingRevision != revision && model.nowPlaying?.title == "Genesis 2")
    }

    @Test func aJumpStandsOnItsVerseUntilItsFirstWord() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        // 15400...15599 is the silence that leads into 1:3. Run on from 1:2 it would keep the
        // mark on 1:2's last word; after a jump the place is 1:3, with no word yet.
        model.tick()
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == nil)
        play(model, to: 15599)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == nil)
        play(model, to: 15600)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 0)
        model.skipVerse(1)
        #expect(player.time == 20400)
        model.tick()
        #expect(model.currentVerse == ref("GEN", 1, 4) && model.currentWord == nil)
        model.pause()
        #expect(model.currentVerse == ref("GEN", 1, 4) && model.currentWord == nil)
        #expect(model.resumePoint == ListeningPosition(verse: ref("GEN", 1, 4), ms: 20400, rate: 1))
        model.skipVerse(-1)
        model.tick()
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == nil && player.time == 15400)
        #expect(model.followToken == 3) // the start and the two skips; ticks never bump it
    }

    @Test func theFirstVerseOfATrackStartsWithItsHeading() {
        let model = makeModel()
        // "Listen from here" on the first verse of a chapter, and Play on its first page.
        #expect(model.start(at: ref("GEN", 2, 1)))
        #expect(player.loaded == "GEN-002" && player.time == 0)
        #expect(model.currentVerse == ref("GEN", 2, 1) && model.currentWord == nil)
        play(model, to: 600) // the heading is being spoken
        #expect(model.currentVerse == ref("GEN", 2, 1) && model.currentWord == nil)
        play(model, to: 1200)
        #expect(model.currentVerse == ref("GEN", 2, 1) && model.currentWord == 0)
        #expect(model.start(at: ref("GEN", 2, 1), word: 0))
        #expect(player.time == 0 && model.currentWord == nil)
        #expect(model.start(at: ref("GEN", 2, 1), word: 2))
        #expect(player.time == 2000 && model.currentWord == 2)

        // Next and previous chapter (the lock screen) and a skip into a new track.
        model.start(at: ref("GEN", 1, 3))
        #expect(player.time == 15400) // not the first verse of its track: its own seek point
        model.nextChapter()
        #expect(model.currentVerse == ref("GEN", 2, 1) && player.time == 0)
        model.previousChapter() // still in the heading: the chapter before
        #expect(model.currentVerse == ref("GEN", 1, 1) && player.loaded == "GEN-001" && player.time == 0)
        model.start(at: ref("GEN", 50, 26))
        model.skipVerse(1)
        #expect(model.currentVerse == ref("EXO", 1, 1) && player.time == 0)

        // A place saved inside the heading is picked up there.
        play(model, to: 600)
        model.stop()
        #expect(model.resumePoint == ListeningPosition(verse: ref("EXO", 1, 1), ms: 600, rate: 1))
        #expect(model.resume())
        #expect(player.time == 600 && model.currentVerse == ref("EXO", 1, 1) && model.currentWord == nil)
    }

    @Test func playThatDoesNotStartShowsPausedAndSaysWhy() {
        let model = makeModel()
        player.refusesToPlay = true
        // Nothing open: the session stays closed.
        #expect(!model.start(at: ref("GEN", 1, 3)))
        #expect(!model.isActive && !model.isPlaying && !player.playing)
        #expect(model.problem == .couldNotPlay && !model.problem!.message.isEmpty)
        #expect(!model.resume())

        player.refusesToPlay = false
        #expect(model.start(at: ref("GEN", 1, 3)))
        #expect(model.isPlaying && model.problem == nil)
        play(model, to: 16100)
        model.pause()

        // Play in an open session.
        player.refusesToPlay = true
        #expect(!model.resume())
        #expect(model.isActive && !model.isPlaying && !player.playing && model.problem == .couldNotPlay)
        model.togglePlay()
        #expect(!model.isPlaying && model.problem == .couldNotPlay)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)

        // "Listen from here" in an open session moves the place and waits there.
        #expect(!model.start(at: ref("GEN", 1, 5)))
        #expect(model.isActive && !model.isPlaying && model.problem == .couldNotPlay)
        #expect(model.currentVerse == ref("GEN", 1, 5) && player.time == 27800)

        player.refusesToPlay = false
        #expect(model.resume())
        #expect(model.isPlaying && player.playing && model.problem == nil)

        // The next track loads but will not start.
        player.refusesToPlay = true
        play(model, to: 37700)
        #expect(player.loaded == "GEN-002" && !player.playing)
        #expect(model.isActive && !model.isPlaying && model.problem == .couldNotPlay)
        #expect(model.currentVerse == ref("GEN", 2, 1))
        player.refusesToPlay = false
        #expect(model.resume() && player.playing && player.time == 0)

        // A skip into another track while playing.
        player.refusesToPlay = true
        model.skipVerse(-1)
        #expect(model.currentVerse == ref("GEN", 1, 5) && !model.isPlaying && model.problem == .couldNotPlay)
    }

    @Test func aMediaServicesResetKeepsThePlace() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 16100)
        model.pause()
        player.loseEverything()
        model.audioOutputWasReset()
        #expect(player.loads == ["GEN-001", "GEN-001"] && player.time == 16100 && !player.playing)
        #expect(model.isActive && !model.isPlaying && model.problem == nil)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)
        #expect(model.resumePoint == ListeningPosition(verse: ref("GEN", 1, 3), ms: 16100, rate: 1))
        #expect(model.resume() && player.playing && player.time == 16100)

        // While playing: back to the last save, a few seconds old at most, and paused.
        clock.advance(6)
        play(model, to: 16150)
        clock.advance(1)
        play(model, to: 16500)
        #expect(model.currentWord == 2)
        player.loseEverything()
        model.audioOutputWasReset()
        #expect(!model.isPlaying && !player.playing && player.time == 16150)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)

        // A skip is saved at once, so a reset straight after it does not undo it.
        #expect(model.resume())
        model.skipVerse(1)
        player.loseEverything()
        model.audioOutputWasReset()
        #expect(player.time == 20400 && model.currentVerse == ref("GEN", 1, 4) && model.currentWord == nil)

        // With no session open the next start loads its file again.
        model.stop()
        player.loseEverything()
        model.audioOutputWasReset()
        #expect(!model.isActive)
        #expect(model.resume() && player.loaded == "GEN-001" && player.playing && player.time == 20400)
    }

    @Test func aResetThatCannotLoadTheTrackLoadsItOnTheNextPlay() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 16100)
        model.pause()
        player.loseEverything()
        player.missing = ["GEN-001"]
        model.audioOutputWasReset()
        #expect(model.isActive && !model.isPlaying && model.problem == .missingAudio(file: "GEN-001"))
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1)
        #expect(model.resumePoint?.ms == 16100) // the saved place is left alone
        model.tick()
        #expect(model.currentVerse == ref("GEN", 1, 3))
        #expect(!model.resume() && !model.isPlaying)
        player.missing = []
        #expect(model.resume())
        #expect(player.loaded == "GEN-001" && player.playing && player.time == 15400 && model.problem == nil)
    }

    @Test func listenFromHereIsOfferedOnlyWhereTheAudioFileIs() {
        let model = makeModel()
        #expect(model.canListen(at: ref("GEN", 2, 1))) // until the app says otherwise, every file counts
        model.audioFileAvailable = { $0 != "GEN-002" }
        #expect(!model.canListen(at: ref("GEN", 2, 1)) && !model.canListen(at: ref("GEN", 2, 4)))
        #expect(model.canListen(at: ref("GEN", 1, 3)) && model.canListen(at: ref("EXO", 1, 2)))
        #expect(!model.canListen(at: ref("PSA", 23, 1)))
    }

    @Test func theChosenSleepMinutesAreKnown() {
        let model = makeModel()
        #expect(model.activeSleepMinutes == nil)
        model.start(at: ref("GEN", 1, 1))
        model.setSleepTimer(minutes: 30)
        #expect(model.activeSleepMinutes == 30)
        model.setSleepTimer(.endOfChapter)
        #expect(model.activeSleepMinutes == nil)
        model.setSleepTimer(minutes: 15)
        #expect(model.activeSleepMinutes == 15)
        model.setSleepTimer(.until(clock.now.addingTimeInterval(60)))
        #expect(model.activeSleepMinutes == nil)
        model.setSleepTimer(minutes: 15)
        clock.advance(900)
        play(model, to: 2000) // the timer runs out
        #expect(!model.isPlaying && model.sleepTimer == .off && model.activeSleepMinutes == nil)
        model.setSleepTimer(minutes: 60)
        model.setSleepTimer(.off)
        #expect(model.activeSleepMinutes == nil)
    }

    @Test func followingTheReading() {
        let model = makeModel()
        model.returnToReading()
        #expect(model.followToken == 0 && !model.following)
        model.start(at: ref("GEN", 1, 1))
        #expect(model.following && model.followToken == 1)
        model.stopFollowing()
        #expect(!model.following)
        model.skipVerse(1) // not following: the page is left alone
        #expect(model.followToken == 1)
        model.returnToReading()
        #expect(model.following && model.followToken == 2)
        model.skipVerse(1)
        #expect(model.followToken == 3)
        model.stopFollowing()
        model.start(at: ref("GEN", 1, 4)) // "Listen from here" follows again
        #expect(model.following && model.followToken == 4)
    }

    @Test func missingAudioAndMissingVoice() {
        player.missing = ["GEN-002"]
        let model = makeModel()
        #expect(!model.start(at: ref("GEN", 2, 1)))
        #expect(model.problem == .missingAudio(file: "GEN-002") && !model.isActive)
        #expect(!model.start(at: ref("PSA", 23, 1)))
        #expect(model.problem == .noVoice(book: "PSA"))
        #expect(!model.canListen(at: ref("PSA", 23, 1)) && model.canListen(at: ref("GEN", 2, 1)))
        #expect(!model.problem!.message.isEmpty)

        // Rolling over into a missing file pauses with the problem shown; nothing crashes.
        #expect(model.start(at: ref("GEN", 1, 5)))
        #expect(model.problem == nil)
        play(model, to: 37700)
        #expect(!model.isPlaying && model.isActive && model.problem == .missingAudio(file: "GEN-002"))
        #expect(model.currentVerse == ref("GEN", 2, 1))
        model.tick()
        #expect(!model.resume())
        model.skipVerse(-1)
        #expect(model.currentVerse == ref("GEN", 1, 5) && player.loaded == "GEN-001")
        #expect(model.resume() && player.playing)
    }

    @Test func unavailableWithoutAPlayerOrAVoice() {
        let none = ListeningModel(store: Fixture.store, timing: TimingStore(store: Fixture.store))
        #expect(!none.isAvailable)
        #expect(!none.start(at: ref("GEN", 1, 1)) && none.problem == .unavailable)
        let silent = makeModel(store: .sample)
        #expect(!silent.isAvailable && !silent.canListen(at: ref("GEN", 1, 1)))
        #expect(!silent.start(at: ref("GEN", 1, 1)))
    }

    @Test func stopKeepsThePlaceToResume() {
        let model = makeModel()
        #expect(!model.resume()) // nothing to resume yet
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 16100)
        model.stop()
        #expect(!model.isActive && !model.isPlaying && !player.playing)
        #expect(model.currentVerse == nil && model.currentWord == nil && !model.following)
        #expect(model.resumePoint == ListeningPosition(verse: ref("GEN", 1, 3), ms: 16100, rate: 1))
        #expect(model.resume())
        #expect(model.isActive && model.isPlaying && model.following && model.followToken == 2)
        #expect(model.currentVerse == ref("GEN", 1, 3) && model.currentWord == 1 && player.time == 16100)
    }

    @Test func rateChosenWithNoSessionIsSaved() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 3))
        play(model, to: 16100)
        model.stop()
        model.setRate(1.5)
        #expect(model.savedPosition == ListeningPosition(verse: ref("GEN", 1, 3), ms: 16100, rate: 1.5))
    }

    @Test func seekWithinTheTrack() {
        let model = makeModel()
        model.start(at: ref("GEN", 1, 1))
        model.seek(toTrackMs: 20700)
        #expect(player.time == 20700 && model.currentVerse == ref("GEN", 1, 4) && model.currentWord == 0)
        #expect(model.followToken == 2)
    }

    @Test func savesWithTheReadingStateAndResumesAfterARelaunch() throws {
        let dir = Fixture.tempDirectory()
        let clock = clock
        let model = try AppModel(store: BibleStore(directory: Fixture.directory), saveDirectory: dir, now: { clock.now })
        model.listening.attach(player)
        model.readerDidShow(ref("GEN", 1, 2))
        model.listening.start(at: ref("GEN", 1, 3))
        #expect(ReadingState.load(from: dir).listening == ListeningPosition(verse: ref("GEN", 1, 3), ms: 15400, rate: 1))

        clock.advance(1)
        play(model.listening, to: 16100)
        #expect(ReadingState.load(from: dir).listening?.ms == 15400) // debounced
        clock.advance(5)
        play(model.listening, to: 16150)
        #expect(ReadingState.load(from: dir).listening?.ms == 16150)
        model.listening.setRate(1.25)
        play(model.listening, to: 16200)
        model.listening.pause()
        let saved = ReadingState.load(from: dir)
        #expect(saved.listening == ListeningPosition(verse: ref("GEN", 1, 3), ms: 16200, rate: 1.25))
        #expect(saved.position == ref("GEN", 1, 2)) // the reading place is kept beside it

        let relaunched = try AppModel(store: BibleStore(directory: Fixture.directory), saveDirectory: dir)
        let player2 = FakePlayer()
        relaunched.listening.attach(player2)
        #expect(!relaunched.listening.isActive)
        #expect(relaunched.listening.rate == 1.25 && player2.rate == 1.25)
        #expect(relaunched.listening.resume())
        #expect(player2.loaded == "GEN-001" && player2.time == 16200 && player2.playing)
        #expect(relaunched.listening.currentVerse == ref("GEN", 1, 3) && relaunched.listening.currentWord == 1)
        relaunched.saveNow()
        #expect(ReadingState.load(from: dir).listening?.verse == ref("GEN", 1, 3))
    }

    @Test func aSavedTimeOutsideItsVerseStartsTheVerse() throws {
        let dir = Fixture.tempDirectory()
        try ReadingState(listening: ListeningPosition(verse: ref("GEN", 1, 3), ms: 30000)).save(to: dir)
        let model = try AppModel(store: BibleStore(directory: Fixture.directory), saveDirectory: dir)
        model.listening.attach(player)
        #expect(model.listening.resume())
        #expect(player.time == 15400 && model.listening.currentVerse == ref("GEN", 1, 3))

        let olderFile = Fixture.tempDirectory()
        try Data(#"{"schemaVersion":1,"position":{"book":"GEN","chapter":1,"verse":4},"backStack":[]}"#.utf8)
            .write(to: olderFile.appendingPathComponent(ReadingState.fileName))
        let older = try AppModel(store: BibleStore(directory: Fixture.directory), saveDirectory: olderFile)
        #expect(older.position == ref("GEN", 1, 4) && older.listening.resumePoint == nil)
    }
}
