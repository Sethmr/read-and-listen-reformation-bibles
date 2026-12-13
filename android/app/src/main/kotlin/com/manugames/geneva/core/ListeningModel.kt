package com.manugames.geneva.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.math.abs
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonEncoder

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
data class ListeningPosition(
    val verse: VerseRef,
    val ms: Int,
    val rate: Float? = null,
    /** The plan's day being listened to, so play after a relaunch carries on through it. */
    @Serializable(with = LenientQueueSerializer::class)
    val queue: ListeningQueue? = null,
)

/**
 * A saved field read on its own: one that does not read (another version's, or damaged) is taken
 * as never set, and costs only itself, not the place saved beside it.
 */
abstract class LenientSerializer<T : Any>(
    private val inner: KSerializer<T>,
    private val accept: (T) -> T? = { it },
) : KSerializer<T?> {
    override val descriptor: SerialDescriptor = JsonElement.serializer().descriptor

    override fun deserialize(decoder: Decoder): T? {
        val element = (decoder as? JsonDecoder)?.decodeJsonElement() ?: return null
        val value = try {
            decoder.json.decodeFromJsonElement(inner, element)
        } catch (_: Exception) {
            return null
        }
        return accept(value)
    }

    override fun serialize(encoder: Encoder, value: T?) {
        val json = encoder as? JsonEncoder ?: return
        json.encodeJsonElement(value?.let { json.json.encodeToJsonElement(inner, it) } ?: JsonNull)
    }
}

/** A queue that does not read costs the queue, not the listening place. */
internal object LenientQueueSerializer :
    LenientSerializer<ListeningQueue>(ListeningQueue.serializer(), { if (it.isValid) it.at(it.index) else null })

/** A rating record that does not read is taken as never set; the reading place still loads. */
internal object LenientRatingSerializer : LenientSerializer<RatingRecord>(RatingRecord.serializer(), { r ->
    r.copy(finished = r.finished.take(RatingGate.CHAPTERS_NEEDED))
})

enum class ListeningProblem(val message: String) {
    Unavailable("Listening is not available."),
    NoVoice("This book has no recording."),
    MissingAudio("The recording for this passage is missing."),
    /** The book's narration is a download that is not on the device yet (Narration.kt). */
    NotDownloaded("The narration of this book has not been downloaded yet."),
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

    /**
     * A plan's day being listened to, or null for ordinary listening. While it is set the
     * narration plays its entries one after another, next and previous move between them, and it
     * ends, paused, after the last (see `ListeningQueue`).
     */
    var queue by mutableStateOf<ListeningQueue?>(null)
        private set

    /** The minutes option chosen for a running timed sleep timer, for the check mark. */
    val activeSleepMinutes: Int? get() = if (sleepTimer is SleepTimer.Until) chosenSleepMinutes else null

    var player: AudioPlaying? = null
        private set
    var onSaveRequest: (() -> Unit)? = null

    /** The narration played to the end of a chapter and on into the next (not a skip or a seek). */
    var onChapterHeard: ((ChapterRef) -> Unit)? = null

    /**
     * Called with the queue standing on an entry the narration has just played to its end (not
     * after a skip or a seek past it). `queue` is still set when it is called.
     */
    var onQueueEntryHeard: ((ListeningQueue) -> Unit)? = null

    /** Called when the reader closes the session (the player bar goes). */
    var onSessionEnded: (() -> Unit)? = null

    /** Whether a track's audio file is in the app. The app wires it to its assets. */
    var audioFileAvailable: (String) -> Boolean = { true }

    /**
     * Whether a book's narration is on the device. AppModel sets it from `Narration`; a track of a
     * book that is not there fails with `NotDownloaded`.
     */
    var bookOnDevice: (String) -> Boolean = { true }

    /** Called when listening reached a book that is not downloaded (AppModel offers the download). */
    var onNotDownloaded: ((String) -> Unit)? = null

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
        if (!isAvailable || !timing.hasTiming(ref.book) || !bookOnDevice(ref.book)) return false
        val location = timing.locate(store.resolve(ref)) ?: return false
        return audioFileAvailable(location.file)
    }

    /** What to save: the live place in a session, else `resumePoint`. */
    val savedPosition: ListeningPosition?
        get() {
            val verse = currentVerse
            if (!isActive || verse == null) return resumePoint?.let { ListeningPosition(it.verse, it.ms, rate, it.queue) }
            val live = if (loadedFile == track?.file) player?.currentMs else null
            val ms = live ?: timing.locate(verse)?.let { seekPoint(it) } ?: 0
            return ListeningPosition(verse, ms, rate, queue)
        }

    /** The lock screen's title: "Genesis 1", or while a plan's day plays the part ("Psalm 119:1–24"). */
    val nowPlayingTitle: String?
        get() {
            val verse = currentVerse ?: return null
            if (!isActive) return null
            return queue?.current?.title ?: store.format(verse.chapterRef)
        }

    /** While a plan's day plays, its name ("M'Cheyne's calendar, December 9"); else null. */
    val nowPlayingAlbum: String? get() = if (isActive) queue?.title?.takeIf { it.isNotEmpty() } else null

    /** Whether `nextChapter()` goes anywhere (the lock screen's next button). */
    val canGoToNext: Boolean
        get() {
            val current = currentVerse
            if (!isActive || current == null) return false
            queue?.let { return it.hasNext }
            return timing.nextChapterStart(current) != null
        }

    /** The length of the loaded track, for the lock screen. */
    val trackDurationMs: Int? get() = track?.durationMs

    // Intents

    /** "Listen from here". false and `problem` set when it cannot. */
    fun start(ref: VerseRef, word: Int? = null): Boolean {
        val verse = store.resolve(ref)
        val ms = word?.takeIf { it > 0 }?.let { timing.wordStartMs(verse, it) }
        leaveQueue()
        return open(verse, ms)
    }

    /**
     * Plays a plan's day (`queue`), from the start of `queue.current` or, when `from` is a saved
     * place inside that entry, from there. Moves the audio if a session is open. Returns false
     * (and sets `problem`) when it cannot play; the queue is then not kept.
     */
    fun start(queue: ListeningQueue, from: ListeningPosition? = null): Boolean {
        var q = queue
        var verse = entryStart(q.current) ?: q.current.first
        var ms: Int? = null
        val saved = from
        if (saved != null) {
            val i = q.entryIndex(saved.verse)
            if (i != null && canListen(saved.verse)) {
                q = q.at(i)
                verse = saved.verse
                ms = saved.ms
            }
        }
        // An entry with no recording is passed over.
        val playable = (q.index until q.entries.size).firstOrNull { i -> entryStart(q.entries[i])?.let { canListen(it) } == true }
        if (playable == null) {
            problem = if (timing.isAvailable && player != null) ListeningProblem.NoVoice else ListeningProblem.Unavailable
            return false
        }
        if (playable != q.index) {
            q = q.at(playable)
            verse = entryStart(q.current) ?: q.current.first
            ms = null
        }
        val before = this.queue
        this.queue = q
        if (!open(verse, ms) && !isActive) {
            this.queue = before
            return false
        }
        return isPlaying
    }

    /** Play. With no session it reopens at `resumePoint`. false when there is nothing to resume. */
    fun resume(): Boolean {
        if (!isActive) {
            val point = resumePoint ?: return false
            queue = point.queue?.let { saved -> saved.entryIndex(point.verse)?.let { saved.at(it) } }
            val started = open(point.verse, point.ms)
            if (!isActive) queue = null
            return started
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
        queue?.let {
            skipVerseInQueue(it, current, delta)
            return
        }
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
        queue?.let { q ->
            // In a plan's day: the start of its next part; after the last there is nothing.
            if (!q.hasNext) return
            val next = q.at(q.index + 1)
            queue = next
            jump(entryStart(next.current) ?: next.current.first)
            return
        }
        jump(timing.nextChapterStart(current) ?: return)
    }

    /** To the start of this chapter, or to the previous one when within 3 s of the start. */
    fun previousChapter() {
        val current = currentVerse
        if (!isActive || current == null) return
        queue?.let { q0 ->
            // In a plan's day: the start of this part, or of the part before when already at its start.
            var q = q0
            val start = entryStart(q.current) ?: q.current.first
            val startMs = timing.locate(start)?.startMs
            if (q.hasPrevious && current == start && startMs != null &&
                (player?.currentMs ?: 0) - startMs <= RESTART_CHAPTER_THRESHOLD_MS
            ) {
                q = q.at(q.index - 1)
            }
            queue = q
            jump(entryStart(q.current) ?: q.current.first)
            return
        }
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
        // A seek out of the plan's day leaves it; ordinary listening goes on from there.
        val q = queue
        val verse = currentVerse
        if (q != null && verse != null) {
            val i = q.entryIndex(verse)
            queue = if (i == null) null else if (i != q.index) q.at(i) else q
        }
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
        queue = null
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
        onSessionEnded?.invoke()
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
        if (isPlaying && queueEntryEnded(ms, track)) {
            finishQueueEntry()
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
        // In a plan's day, a part that ends in this track is over: go to the next part.
        queue?.let { q ->
            val last = lastTimedVerse(q.current)
            if (last != null && timing.locate(last)?.track == track.id) {
                finishQueueEntry()
                return
            }
        }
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

    // A plan's day

    /** Ordinary listening from here on. */
    private fun leaveQueue() {
        if (queue != null) queue = null
    }

    /** Within a plan's day a verse skip stays in it: past the end of a part it goes to the start
     *  of the next, before the start to the last verse of the one before. */
    private fun skipVerseInQueue(start: ListeningQueue, current: VerseRef, delta: Int) {
        var q = start
        var target = current
        for (step in 0 until abs(delta)) {
            val entry = q.current
            if (delta > 0) {
                val next = timing.verseAfter(target)
                if (next != null && entry.contains(next)) {
                    target = next
                } else if (q.hasNext) {
                    q = q.at(q.index + 1)
                    target = entryStart(q.current) ?: q.current.first
                } else {
                    break
                }
            } else {
                val previous = timing.verseBefore(target)
                if (previous != null && entry.contains(previous)) {
                    target = previous
                } else if (q.hasPrevious) {
                    q = q.at(q.index - 1)
                    target = lastTimedVerse(q.current) ?: q.current.first
                } else {
                    break
                }
            }
        }
        if (target == current && delta > 0) return
        queue = q
        jump(target)
    }

    /** The last verse of an entry that the voice reads (a verse may have no recording). */
    private fun lastTimedVerse(entry: ListeningQueue.Entry): VerseRef? {
        var verse = entry.last
        while (timing.locate(verse) == null) {
            if (verse.verse <= entry.first.verse) return null
            verse = VerseRef(verse.book, verse.chapter, verse.verse - 1)
        }
        return verse
    }

    /** The first verse of an entry that the voice reads. */
    private fun entryStart(entry: ListeningQueue.Entry): VerseRef? {
        var verse = entry.first
        while (timing.locate(verse) == null) {
            if (verse.verse >= entry.last.verse) return null
            verse = VerseRef(verse.book, verse.chapter, verse.verse + 1)
        }
        return verse
    }

    /** Whether any part of `queue` can be listened to here. */
    fun canListen(queue: ListeningQueue): Boolean = queue.entries.any { e -> entryStart(e)?.let { canListen(it) } == true }

    /**
     * Whether the narration, playing on at `ms`, has passed the end of the queue's current entry:
     * the next verse's lead-in has begun. An entry that ends with its track ends in
     * `trackDidFinish` instead.
     */
    private fun queueEntryEnded(ms: Int, track: VoiceTrack): Boolean {
        val q = queue ?: return false
        val last = lastTimedVerse(q.current) ?: return false
        val location = timing.locate(last) ?: return false
        if (location.track != track.id) return false
        val after = track.verses.getOrNull(location.verseIndex + 1) ?: return false
        // Only while the place is in the entry (a seek out of it leaves the queue).
        val verse = currentVerse ?: return false
        if (!q.current.contains(verse) && verse != track.ref(location.verseIndex + 1)) return false
        return after.startMs <= ms
    }

    /** The current entry was heard to its end: tick it, then play the next, or, after the last,
     *  pause at what follows and leave the queue. */
    private fun finishQueueEntry() {
        val q = queue ?: return
        val entry = q.current
        onQueueEntryHeard?.invoke(q)
        // A whole chapter heard out counts for the rating prompt as any chapter does.
        if (entry.wholeChapter) onChapterHeard?.invoke(entry.chapter)
        if (!q.hasNext) {
            queue = null
            val after = lastTimedVerse(entry)?.let { timing.verseAfter(it) }
            if (after != null) {
                // Paused first, so the move to what follows makes no sound.
                player?.pause()
                markPlaying(false)
                jump(after)
            } else {
                // The day ended with the last verse of the voice.
                player?.pause()
                reachedEnd = true
                standingAt = null
                markPlaying(false)
                save(immediately = true)
            }
            return
        }
        // The next part that has a recording; one without is passed over.
        var next = q.at(q.index + 1)
        while (entryStart(next.current)?.let { canListen(it) } != true && next.hasNext) next = next.at(next.index + 1)
        queue = next
        jump(entryStart(next.current) ?: next.current.first)
        if (sleepTimer == SleepTimer.EndOfChapter) {
            // The timer set for the end of the chapter stops between the parts.
            sleepTimer = SleepTimer.Off
            pause()
        }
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
            if (!bookOnDevice(track.id.book)) {
                loadedFile = null
                problem = ListeningProblem.NotDownloaded
                onNotDownloaded?.invoke(track.id.book)
                return false
            }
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
