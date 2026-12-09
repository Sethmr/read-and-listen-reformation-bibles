package com.manugames.geneva.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.math.abs
import kotlinx.serialization.Serializable

// Listening (read-along). A port of GenevaCore/Sources/GenevaCore/ListeningModel.swift, kept
// line for line where it can be so the two apps behave the same. Main thread only.

/** What plays the audio. The app implements it with Media3. */
interface AudioPlaying {
    /** Load `<file>.m4a` at time 0, paused. false when missing or unreadable. */
    fun load(file: String, title: String): Boolean

    /** false when playing could not start. */
    fun play(): Boolean
    fun pause()

    /** Does not change play/pause. */
    fun seek(toMs: Int)

    /** Pitch kept. Must not start playback while paused. */
    fun setRate(rate: Float)
    val currentMs: Int
    var onTrackFinished: (() -> Unit)?
}

sealed interface SleepTimer {
    data object Off : SleepTimer
    data object EndOfChapter : SleepTimer
    data class Until(val deadlineMs: Long) : SleepTimer
}

/** Where listening is: the verse, the time in its track, and the speed. */
@Serializable
data class ListeningPosition(val verse: VerseRef, val ms: Int, val rate: Float? = null)

enum class ListeningProblem(val message: String) {
    Unavailable("Listening is not available."),
    NoVoice("This book has no recording."),
    MissingAudio("The recording for this passage is missing."),
    CouldNotPlay("Could not start playing. Try again when other audio has stopped."),
}

class ListeningModel(
    val store: BibleStore,
    val timing: TimingStore,
    resumeFrom: ListeningPosition? = null,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** A session is open: show the player bar. */
    var isActive by mutableStateOf(false)
        private set
    var isPlaying by mutableStateOf(false)
        private set

    /** Verse being read or paused on. null when no session. */
    var currentVerse by mutableStateOf<VerseRef?>(null)
        private set

    /** Word being spoken, 0-based over the verse text split on single spaces. */
    var currentWord by mutableStateOf<Int?>(null)
        private set
    var rate by mutableStateOf(1f)
        private set

    /** The page follows the audio. When false during a session, the bar shows "Back to the reading". */
    var following by mutableStateOf(false)
        private set
    var sleepTimer by mutableStateOf<SleepTimer>(SleepTimer.Off)
        private set

    /** Bumped when the reader must bring `currentVerse` on screen now. */
    var followToken by mutableIntStateOf(0)
        private set
    var problem by mutableStateOf<ListeningProblem?>(null)

    /** Where listening last was. Saved with the reading state; survives a relaunch. */
    var resumePoint by mutableStateOf(resumeFrom)
        private set

    /** The minutes option chosen for a running timed sleep timer, for the check mark. */
    val activeSleepMinutes: Int? get() = if (sleepTimer is SleepTimer.Until) chosenSleepMinutes else null

    var player: AudioPlaying? = null
        private set
    var onSaveRequest: (() -> Unit)? = null

    /** The narration played to the end of a chapter and on into the next (not a skip or a seek). */
    var onChapterHeard: ((ChapterRef) -> Unit)? = null

    /** Whether a track's audio file is in the app. The app wires it to its assets. */
    var audioFileAvailable: (String) -> Boolean = { true }

    /** Loads the next book's timing off the main thread. The app wires it to a background thread. */
    var preloader: (String) -> Unit = { timing.preload(it) }

    private var chosenSleepMinutes: Int? = null
    private var track: VoiceTrack? = null
    private var loadedFile: String? = null
    private var lastSave: Long? = null
    private var reachedEnd = false
    private var standingAt: Int? = null

    init {
        resumeFrom?.rate?.let { rate = snapRate(it) }
    }

    fun attach(player: AudioPlaying) {
        this.player = player
        player.onTrackFinished = { trackDidFinish() }
        player.setRate(rate)
    }

    val isAvailable: Boolean get() = player != null && timing.isAvailable

    fun canListen(ref: VerseRef): Boolean {
        if (!isAvailable || !timing.hasTiming(ref.book)) return false
        val location = timing.locate(store.resolve(ref)) ?: return false
        return audioFileAvailable(location.file)
    }

    /** What to save: the live place in a session, else `resumePoint`. */
    val savedPosition: ListeningPosition?
        get() {
            val verse = currentVerse
            if (!isActive || verse == null) return resumePoint?.let { ListeningPosition(it.verse, it.ms, rate) }
            val live = if (loadedFile == track?.file) player?.currentMs else null
            val ms = live ?: timing.locate(verse)?.let { seekPoint(it) } ?: 0
            return ListeningPosition(verse, ms, rate)
        }

    /** The length of the loaded track, for the lock screen. */
    val trackDurationMs: Int? get() = track?.durationMs

    // Intents

    /** "Listen from here". false and `problem` set when it cannot. */
    fun start(ref: VerseRef, word: Int? = null): Boolean {
        val verse = store.resolve(ref)
        val ms = word?.takeIf { it > 0 }?.let { timing.wordStartMs(verse, it) }
        return open(verse, ms)
    }

    /** Play. With no session it reopens at `resumePoint`. false when there is nothing to resume. */
    fun resume(): Boolean {
        if (!isActive) {
            val point = resumePoint ?: return false
            return open(point.verse, point.ms)
        }
        val player = player ?: return false
        val track = track ?: return false
        val verse = currentVerse ?: return false
        // A timer that ran out while paused would otherwise pause again on the first tick.
        (sleepTimer as? SleepTimer.Until)?.let { if (now() >= it.deadlineMs) sleepTimer = SleepTimer.Off }
        var moved = false
        if (loadedFile != track.file || reachedEnd) {
            // After the end of the voice, play says the last verse again.
            val location = timing.locate(verse)
            val ms = if (reachedEnd) location?.startMs ?: 0 else location?.let { seekPoint(it) } ?: 0
            reachedEnd = false
            if (!load(track)) return false
            player.seek(ms)
            standingAt = location?.verseIndex
            moved = true
        }
        if (!player.play()) {
            playFailed()
            return false
        }
        problem = null
        markPlaying(true)
        if (moved) save(immediately = true)
        return true
    }

    fun pause() {
        if (!isActive) return
        val player = player ?: return
        player.pause()
        // At the end of the voice the player has rewound; the mark stays on the last word.
        if (loadedFile == track?.file && !reachedEnd) updateSpoken(player.currentMs, applySleepTimer = false)
        markPlaying(false)
        save(immediately = true)
    }

    fun togglePlay() {
        if (isPlaying) pause() else resume()
    }

    /** -1 back, +1 forward; crosses tracks and books; keeps play/pause. */
    fun skipVerse(delta: Int) {
        val current = currentVerse
        if (!isActive || current == null || delta == 0) return
        var target: VerseRef = current
        repeat(abs(delta)) {
            target = (if (delta > 0) timing.verseAfter(target) else timing.verseBefore(target)) ?: return@repeat
        }
        if (target == current && delta > 0) return
        jump(target)
    }

    fun nextChapter() {
        val current = currentVerse
        if (!isActive || current == null) return
        jump(timing.nextChapterStart(current) ?: return)
    }

    /** To the start of this chapter, or to the previous one when within 3 s of the start. */
    fun previousChapter() {
        val current = currentVerse
        if (!isActive || current == null) return
        val start = timing.chapterStart(current) ?: return
        var target = start
        val startMs = timing.locate(start)?.startMs
        if (current == start && startMs != null && (player?.currentMs ?: 0) - startMs <= RESTART_CHAPTER_THRESHOLD_MS) {
            target = timing.previousChapterStart(start) ?: start
        }
        jump(target)
    }

    /** The lock screen's scrubber, within the current track. */
    fun seek(toTrackMs: Int) {
        val player = player ?: return
        val track = track ?: return
        if (!isActive || loadedFile != track.file) return
        val ms = toTrackMs.coerceIn(0, track.durationMs)
        reachedEnd = false
        standingAt = null
        player.seek(ms)
        updateSpoken(ms, applySleepTimer = false)
        if (following) followToken++
        save(immediately = true)
    }

    fun chooseRate(newRate: Float) {
        val snapped = snapRate(newRate)
        if (snapped == rate) return
        rate = snapped
        player?.setRate(snapped)
        save(immediately = true)
    }

    fun chooseSleepTimer(timer: SleepTimer) {
        sleepTimer = timer
        chosenSleepMinutes = null
    }

    fun chooseSleepTimer(minutes: Int) {
        sleepTimer = SleepTimer.Until(now() + minutes * 60_000L)
        chosenSleepMinutes = minutes
    }

    /** Closes the session (the bar goes); keeps the place in `resumePoint`. */
    fun stop() {
        if (!isActive) return
        resumePoint = savedPosition
        player?.pause()
        isActive = false
        markPlaying(false)
        currentVerse = null
        currentWord = null
        following = false
        sleepTimer = SleepTimer.Off
        reachedEnd = false
        standingAt = null
        lastSave = now()
        onSaveRequest?.invoke()
    }

    /** The reader calls it when the person turns a page by hand during a session. */
    fun stopFollowing() {
        if (isActive && following) following = false
    }

    /** "Back to the reading". */
    fun returnToReading() {
        if (!isActive) return
        following = true
        followToken++
    }

    // Tick

    /** Call many times a second while a session is open. */
    fun tick() {
        val player = player ?: return
        val track = track ?: return
        if (!isActive || loadedFile != track.file) return
        val ms = player.currentMs
        if (isPlaying && ms >= track.durationMs) {
            trackDidFinish()
            return
        }
        updateSpoken(ms, applySleepTimer = isPlaying)
        val timer = sleepTimer
        if (isPlaying && timer is SleepTimer.Until && now() >= timer.deadlineMs) {
            sleepTimer = SleepTimer.Off
            pause()
            return
        }
        if (isPlaying) save(immediately = false)
    }

    internal fun trackDidFinish() {
        val player = player ?: return
        val track = track ?: return
        if (!isActive || !isPlaying) return
        val finishedChapter = currentVerse?.chapterRef
        val next = timing.trackAfter(track.id)?.let { timing.track(it) }
        val first = next?.firstVerse
        if (next == null || first == null) {
            // After Revelation 22: stop on the last word, ready to replay the last verse.
            player.pause()
            track.lastVerse?.let { last ->
                setSpoken(last, track.verses.lastOrNull()?.let { if (it.wordCount > 0) it.wordCount - 1 else null })
            }
            reachedEnd = true
            standingAt = null
            markPlaying(false)
            finishedChapter?.let { onChapterHeard?.invoke(it) }
            save(immediately = true)
            return
        }
        // A track starts with its heading; nothing comes before its first verse to stand off.
        standingAt = null
        if (!load(next)) {
            // Stand at the start of the track that could not load, so play tries it again.
            this.track = next
            setSpoken(first, null)
            markPlaying(false)
            save(immediately = true)
            return
        }
        player.seek(0)
        setSpoken(first, null)
        if (finishedChapter != null && first.chapterRef != finishedChapter) onChapterHeard?.invoke(finishedChapter)
        if (sleepTimer == SleepTimer.EndOfChapter && first.chapterRef != finishedChapter) {
            sleepTimer = SleepTimer.Off
            player.pause()
            markPlaying(false)
            save(immediately = true)
        } else if (player.play()) {
            save(immediately = false)
        } else {
            playFailed()
            save(immediately = true)
        }
        preloadNextBook(next)
    }

    // Internals

    private fun open(ref: VerseRef, ms: Int?): Boolean {
        val player = player
        if (player == null || !timing.isAvailable) {
            problem = ListeningProblem.Unavailable
            return false
        }
        val location = timing.locate(ref)
        val track = location?.let { timing.track(it.track) }
        if (location == null || track == null) {
            problem = ListeningProblem.NoVoice
            return false
        }
        if (!load(track)) {
            if (isActive) markPlaying(false)
            return false
        }
        // A saved time is used only if it still falls in that verse.
        val startMs = seekPoint(location)
        var seekMs = startMs
        if (ms != null && ms >= startMs && ms < track.durationMs && timing.position(track.id, ms)?.verse == ref) {
            seekMs = ms
        }
        player.seek(seekMs)
        val started = player.play()
        if (!started && !isActive) {
            // Nothing was open and no sound started: stay closed and say why.
            problem = ListeningProblem.CouldNotPlay
            return false
        }
        // With a session already open the place still moves; it waits there, paused.
        isActive = true
        problem = if (started) null else ListeningProblem.CouldNotPlay
        reachedEnd = false
        if (seekMs == startMs) {
            standingAt = location.verseIndex
            setSpoken(ref, null)
        } else {
            standingAt = null
            setSpoken(ref, timing.position(track.id, seekMs)?.word)
        }
        following = true
        followToken++
        markPlaying(started)
        save(immediately = true)
        preloadNextBook(track)
        return started
    }

    private fun jump(ref: VerseRef) {
        val player = player ?: return
        val location = timing.locate(ref) ?: return
        val track = timing.track(location.track) ?: return
        reachedEnd = false
        if (!load(track)) {
            markPlaying(false)
            return
        }
        player.seek(seekPoint(location))
        problem = null
        standingAt = location.verseIndex
        setSpoken(ref, null)
        if (isPlaying && !player.play()) playFailed()
        if (following) followToken++
        save(immediately = true)
        preloadNextBook(track)
    }

    /** A track's first verse starts at 0, so its spoken heading is heard. */
    private fun seekPoint(location: VerseLocation): Int = if (location.verseIndex == 0) 0 else location.startMs

    private fun playFailed() {
        problem = ListeningProblem.CouldNotPlay
        markPlaying(false)
    }

    private fun load(track: VoiceTrack): Boolean {
        val player = player ?: return false
        if (loadedFile != track.file) {
            val title = track.firstVerse?.let { store.format(it.chapterRef) } ?: store.edition
            if (!audioFileAvailable(track.file) || !player.load(track.file, title)) {
                loadedFile = null
                problem = ListeningProblem.MissingAudio
                return false
            }
            loadedFile = track.file
            player.setRate(rate)
        }
        this.track = track
        return true
    }

    private fun updateSpoken(ms: Int, applySleepTimer: Boolean) {
        val track = track ?: return
        val spoken = timing.position(track.id, ms) ?: return
        var verseIndex = spoken.verseIndex
        var word = spoken.word
        standingAt?.let { standing ->
            if (verseIndex < standing && standing < track.verses.size) {
                // Still in the silence that leads into the verse the audio was put at.
                verseIndex = standing
                word = null
            } else {
                standingAt = null
            }
        }
        // A track may hold more than one chapter. The chapter ends where the next one's lead-in
        // starts, and the sleep timer must stop there, not on that chapter's first word.
        val next = track.verses.getOrNull(verseIndex + 1)
        if (applySleepTimer && sleepTimer == SleepTimer.EndOfChapter && next != null &&
            next.startMs <= ms && next.chapter != track.verses[verseIndex].chapter
        ) {
            verseIndex += 1
            word = null
            standingAt = verseIndex
        }
        val verse = track.ref(verseIndex)
        val previousChapter = currentVerse?.chapterRef
        setSpoken(verse, word)
        // `applySleepTimer` is true only for the tick while playing: the reading ran on into the
        // next chapter. A seek, or a pause that catches up, is not a chapter heard.
        if (applySleepTimer && previousChapter != null && verse.chapterRef != previousChapter &&
            store.nextChapter(previousChapter) == verse.chapterRef
        ) {
            onChapterHeard?.invoke(previousChapter)
        }
        if (applySleepTimer && sleepTimer == SleepTimer.EndOfChapter && previousChapter != null &&
            verse.chapterRef != previousChapter
        ) {
            sleepTimer = SleepTimer.Off
            pause()
        }
    }

    private fun setSpoken(verse: VerseRef, word: Int?) {
        if (currentVerse != verse) currentVerse = verse
        if (currentWord != word) currentWord = word
    }

    private fun markPlaying(playing: Boolean) {
        if (isPlaying != playing) isPlaying = playing
    }

    private fun save(immediately: Boolean) {
        val time = now()
        val last = lastSave
        if (!immediately && last != null && time - last < SAVE_INTERVAL_MS) return
        lastSave = time
        val position = savedPosition
        if (position != resumePoint) resumePoint = position
        onSaveRequest?.invoke()
    }

    private fun preloadNextBook(track: VoiceTrack) {
        if (!timing.isLastTrackOfBook(track.id)) return
        timing.nextBookWithTiming(track.id.book)?.let { preloader(it) }
    }

    companion object {
        val rates: List<Float> = listOf(0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f)
        val sleepTimerMinutes: List<Int> = listOf(15, 30, 60)
        const val SAVE_INTERVAL_MS = 5_000L
        const val RESTART_CHAPTER_THRESHOLD_MS = 3_000

        fun snapRate(value: Float): Float = rates.minBy { abs(it - value) }

        fun rateText(rate: Float): String =
            (if (rate == rate.toInt().toFloat()) rate.toInt().toString() else rate.toString().trimEnd('0')) + "×"
    }
}
