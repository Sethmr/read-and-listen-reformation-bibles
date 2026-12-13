package com.manugames.geneva.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * The one shared object: what is being read, the settings, the saved items and the listening
 * session. Main thread only. A port of GenevaCore/Sources/GenevaCore/AppModel.swift.
 *
 * `io` runs a file write; the app passes a single background thread, tests run it in place.
 */
class AppModel(
    val store: BibleStore,
    timing: TimingStore,
    private val files: SaveFiles = SaveFiles(null),
    private val now: () -> Long = System::currentTimeMillis,
    private val io: (() -> Unit) -> Unit = { it() },
    plans: ReadingPlanCatalog? = null,
    /** The bundled glossary of old words, or null (every edition but the 1599 English). */
    val glossary: Glossary? = null,
    /** The app's version ("1.0.2"): the rating prompt is asked for once in each. */
    private val appVersion: String = "",
    private val zone: () -> java.time.ZoneId = { java.time.ZoneId.systemDefault() },
    /** The bytes of each book's narration, from narration-sizes.json; null when the build has none. */
    narrationSizes: NarrationSizes? = null,
) {
    val parser = ReferenceParser(store)
    val search = BibleSearch(store)

    private var savedSettings = files.load(SETTINGS_FILE, ReaderSettings()).let { it.withFontSize(it.fontSize) }
    private val savedState = files.load(STATE_FILE, ReadingState())

    /** Saved on every change. Typeset again when `layoutKey` changes; recolour when `theme` changes. */
    var settings by mutableStateOf(savedSettings)
        private set

    var library by mutableStateOf(files.load(LIBRARY_FILE, SavedLibrary()))
        private set

    /** Verse at the top of the page being read. Restored at launch. */
    var position by mutableStateOf(store.resolve(savedState.position))
        private set

    /** The first word on the page when the page begins inside `position`. Without it a page that
     *  begins mid-verse would reopen one page early, where that verse starts. */
    var positionWord: Int? = savedState.positionWord
        private set

    /** Bumped by every jump. The reader shows the page holding `position`, without animation. */
    var jumpToken by mutableIntStateOf(0)
        private set

    var backStack by mutableStateOf(savedState.backStack)
        private set

    /** Controls shown over the page. */
    var chromeVisible by mutableStateOf(false)

    /** Long-pressed verse: set it to show the verse sheet, null to dismiss. */
    var selection by mutableStateOf<VerseRef?>(null)

    /** Bumped when something drawn on the typeset page changes (highlights, note marks). */
    var contentRevision by mutableIntStateOf(0)
        private set

    val listening = ListeningModel(store, timing, savedState.listening, now)

    /**
     * The narration download (docs/NARRATION_DOWNLOAD.md). The app calls `narration.configure` at
     * launch; until then it counts the narration as inside the app. Every earlier version saved a
     * reading state and carried the narration inside the app, so a state found before the first
     * launch with narration.json means an update from one of them.
     */
    val narration = Narration(
        books = store.books.map { it.id }.filter { timing.hasTiming(it) },
        sizes = narrationSizes,
        files = files,
        foundOlderState = files.file(STATE_FILE)?.isFile == true,
        io = io,
    )

    /** The bundled reading plans, in the order to offer them; empty for an edition without them. */
    val readingPlans: List<ReadingPlan> = (plans?.plans ?: emptyList()).withIndex().sortedWith(
        compareBy({ ReadingPlan.known.indexOf(it.value.id).let { i -> if (i < 0) ReadingPlan.known.size + it.index else i } }, { it.index }),
    ).map { it.value }

    /** The plans followed and what is ticked in them, saved in `plan-progress.json`. */
    var planProgress by mutableStateOf(PlanProgress.load(files))
        private set

    /** Called after the plans followed or their ticks change (the app reschedules reminders). */
    var onPlansChange: (() -> Unit)? = null

    /** When the chapter of `position` was opened, to tell reading from leafing through. */
    private var chapterOpened = now()

    /** The rule for asking for a rating (docs/SPEC.md, "Asking for a rating"), saved with the place. */
    private val ratingGate = RatingGate(savedState.rating ?: RatingRecord())

    /** Bumped at a calm moment at which the rating prompt may be asked for: a chapter read to its
     *  end by a page turn while nothing plays, or the player bar just closed. The app observes it,
     *  asks, and reports back with `ratingWasAsked()`. */
    var ratingMoment by mutableIntStateOf(0)
        private set

    init {
        listening.onSaveRequest = { saveState() }
        listening.onChapterHeard = { chapterHeard(it) }
        listening.onSessionEnded = { offerRatingMoment() }
        listening.onQueueEntryHeard = { queueEntryHeard(it) }
        listening.bookOnDevice = { narration.isOnDevice(it) }
        listening.onNotDownloaded = { narration.offer() }
    }

    /**
     * True when a listen button for this verse should offer the narration download instead of
     * playing: the book has a recording, but it is a download not on the device yet.
     */
    fun needsNarrationDownload(ref: VerseRef): Boolean =
        narration.source == NarrationSource.Download && listening.isAvailable && listening.timing.hasTiming(ref.book) &&
            !narration.isOnDevice(ref.book)

    val canGoBack: Boolean get() = backStack.isNotEmpty()

    fun updateSettings(change: (ReaderSettings) -> ReaderSettings) {
        val next = change(settings).let { it.withFontSize(it.fontSize) }
        if (next == settings) return
        settings = next
        io { files.save(SETTINGS_FILE, next) }
    }

    // Reading position

    /** The reader calls this on every page turn with the first verse on the page. */
    fun readerDidShow(ref: VerseRef, word: Int? = null, hideControls: Boolean = true) {
        if (hideControls) chromeVisible = false
        if (ref == position && word == positionWord) return
        val left = position.chapterRef
        val openFor = now() - chapterOpened
        // Forward within a chapter: the verses before the new page's top verse were read (or,
        // following the voice, heard). A plan portion ending there is finished.
        // While a plan's day is read aloud the queue ticks what is heard (`queueEntryHeard`).
        if (ref.chapterRef == left && ref.verse > position.verse && (hideControls || listening.queue == null) &&
            (!hideControls || openFor >= MIN_READING_MS)
        ) {
            planChapterFinished(left, throughVerse = ref.verse - 1)
        }
        position = ref
        positionWord = word
        if (ref.chapterRef != left) {
            chapterOpened = now()
            // Forward into the very next chapter, by hand, after at least 10 seconds in it: read
            // to its end. A turn made by following the voice is counted when the chapter is heard out.
            if (hideControls && store.nextChapter(left) == ref.chapterRef) {
                if (openFor >= MIN_READING_MS) planChapterFinished(left)
                if (ratingGate.chapterRead(left, openFor)) offerRatingMoment()
            }
        }
        saveState()
    }

    fun go(ref: VerseRef) {
        val target = store.resolve(ref)
        if (target != position) backStack = (backStack + position).takeLast(BACK_STACK_LIMIT)
        if (target.chapterRef != position.chapterRef) chapterOpened = now()
        position = target
        positionWord = null
        selection = null
        stopFollowingIfJumpedAway()
        jumpToken++
        saveState()
    }

    /** A jump (search, a reference, back, a link) that lands away from the spoken verse stops the
     *  page following the voice, as a turn by hand does; otherwise the next word would pull the
     *  page straight back. A jump to the verse being read ("Listen from here") leaves it on.
     *  (`stopFollowingIfJumpedAway` in iOS's ReaderHostController.) */
    private fun stopFollowingIfJumpedAway() {
        if (listening.isActive && listening.following && listening.currentVerse != position) listening.stopFollowing()
    }

    fun go(ref: ChapterRef) = go(store.firstVerse(ref))

    fun go(parsed: ParsedReference) = go(parsed.target)

    fun goBack() {
        val target = backStack.lastOrNull() ?: return
        backStack = backStack.dropLast(1)
        if (target.chapterRef != position.chapterRef) chapterOpened = now()
        position = store.resolve(target)
        positionWord = null
        selection = null
        stopFollowingIfJumpedAway()
        jumpToken++
        saveState()
    }

    /** Call when the app leaves the foreground. */
    fun saveNow() = saveState()

    private fun saveState() {
        val rating = ratingGate.record.takeIf { it != RatingRecord() }
        val state = ReadingState(position, positionWord, backStack, listening.savedPosition, rating)
        io { files.save(STATE_FILE, state) }
    }

    private fun setLibrary(next: SavedLibrary, redraw: Boolean) {
        if (next == library) return
        library = next
        if (redraw) contentRevision++
        io { files.save(LIBRARY_FILE, next) }
    }

    // Reading plans. The rules are PlanProgress's (docs/READING_PLANS.md): readings finished count,
    // never the calendar. Saved after every change; fed the chapters finished, at the moments above.

    fun readingPlan(id: String): ReadingPlan? = readingPlans.firstOrNull { it.id == id }
    fun planStatus(plan: ReadingPlan): PlanStatus? = planProgress.status(plan)

    /** The plans being followed, in the order of `readingPlans`. */
    val followedPlans: List<PlanStatus> get() = readingPlans.mapNotNull { planStatus(it) }

    /** The time now, from the model's clock. */
    fun currentTime(): Long = now()

    fun startPlan(plan: ReadingPlan, firstDay: Int = 1) = setPlans(planProgress.start(plan, firstDay, now()))
    fun restartPlan(plan: ReadingPlan) = setPlans(planProgress.restart(plan, date = now()))
    fun dropPlan(plan: ReadingPlan) = setPlans(planProgress.drop(plan.id, now()))
    fun pausePlan(plan: ReadingPlan) = setPlans(planProgress.pause(plan.id, now()))
    fun resumePlan(plan: ReadingPlan) = setPlans(planProgress.resume(plan.id, now()))
    fun setPlanReading(done: Boolean, plan: ReadingPlan, day: Int, reading: Int) =
        setPlans(planProgress.setReading(done, plan, day, reading, now()))
    fun setPlanDay(done: Boolean, plan: ReadingPlan, day: Int) = setPlans(planProgress.setDay(done, plan, day, now()))

    /** The narration played a chapter to its end and on into the next. A plan's day being heard
     *  ticks its own parts (`queueEntryHeard`); here only the plans of ordinary listening. */
    private fun chapterHeard(chapter: ChapterRef) {
        if (listening.queue == null) planChapterFinished(chapter)
        val before = ratingGate.record
        ratingGate.chapterHeard(chapter)
        if (ratingGate.record != before) saveState()
    }

    // Rating prompt. `RatingGate` holds the rule; this feeds it and names the calm moments. The
    // app asks with the store's own card and nothing else; what the gate remembers is saved with
    // the reading place, on this device only.

    /** The app came to the front: at launch and on every return. A scripted debug launch does
     *  not call it, so it counts nothing and never asks. */
    fun appCameToFront() {
        val firstUse = ratingGate.record.firstUse
        ratingGate.cameToFront(now())
        if (ratingGate.record.firstUse != firstUse) saveState()
    }

    /** The app went to the background. */
    fun appWentAway() = ratingGate.wentAway(now())

    /** Whether the prompt may be asked for at this instant: the gate allows it and nothing is read
     *  aloud or held over the page by the model. The app adds what only it knows (a sheet, the
     *  first-run hint, the app not being in front). */
    val canAskForRatingNow: Boolean
        get() = !listening.isPlaying && selection == null && ratingGate.mayAsk(appVersion, now(), zone())

    /** The app asked the store for its card. This version does not ask again. */
    fun ratingWasAsked() {
        ratingGate.asked(appVersion, now())
        saveState()
    }

    /** The chapters finished towards the next ask, for tests. */
    val chaptersFinishedForRating: List<ChapterRef> get() = ratingGate.record.finished

    private fun offerRatingMoment() {
        if (canAskForRatingNow) ratingMoment++
    }

    // Listening to a plan's day (docs/READING_PLANS.md, "Listening to a day")

    /** The plan's day `day` as a queue to listen to, standing on the first part not yet done
     *  (the first part when all are). `title` names it on the lock screen. */
    fun listeningQueue(plan: ReadingPlan, day: Int, title: String): ListeningQueue? {
        val queue = ListeningQueue.of(plan, day, title, store) ?: return null
        val status = planStatus(plan) ?: return queue
        val open = queue.entries.indexOfFirst { !status.isDone(day, it.reading, it.partIndex) }
        return if (open >= 0) queue.at(open) else queue
    }

    /** Whether the day can be offered for listening: listening works and the voice reads a book
     *  of the day. Asked as the plan screen draws, so it reads no timing file; whether the audio
     *  files are there is found when `listen` starts. */
    fun canListen(plan: ReadingPlan, day: Int): Boolean {
        if (!listening.isAvailable) return false
        val parts = plan.day(day)?.parts ?: return false
        return parts.any { listening.timing.hasTiming(it.book) }
    }

    /** Plays the plan's day: its parts one after another, each ticked as it is heard to its end,
     *  from the first part not yet done, or from where listening to this day last stopped.
     *  Returns false when it cannot play (`listening.problem` says why). */
    fun listen(plan: ReadingPlan, day: Int, title: String): Boolean {
        val queue = listeningQueue(plan, day, title) ?: return false
        val saved = listening.savedPosition
        // Carry on where this day was left, if that part is still to finish.
        val resume = saved?.takeIf { point ->
            val q = point.queue
            if (q?.plan != plan.id || q.day != day) return@takeIf false
            val i = queue.entryIndex(point.verse) ?: return@takeIf false
            val status = planStatus(plan) ?: return@takeIf false
            i >= queue.index && !status.isDone(day, queue.entries[i].reading, queue.entries[i].partIndex)
        }
        return listening.start(queue, resume)
    }

    /** The narration of a plan's day played one of its parts to the end: tick it in that plan,
     *  and count it in the other plans followed by their own rule. */
    private fun queueEntryHeard(queue: ListeningQueue) {
        val entry = queue.current
        var next = planProgress
        readingPlan(queue.plan)?.let { plan ->
            next = next.partHeard(plan, queue.day, entry.reading, entry.partIndex, entry.part, now())
        }
        if (next.enrollments.isNotEmpty()) {
            next = next.chapterFinished(
                entry.chapter, if (entry.wholeChapter) null else entry.last.verse,
                readingPlans.filter { it.id != queue.plan }, now(),
            ).first
        }
        setPlans(next)
    }

    /** The reading "today's reading" opens: the next one of the first plan being read (not
     *  paused or finished). null when no plan has one. (`AppLinks.todaysReading` on iOS.) */
    val todaysReading: Pair<ReadingPlan, VerseRef>?
        get() {
            for (status in followedPlans) {
                if (status.enrollment.isPaused || status.isFinished) continue
                val day = status.currentDay ?: continue
                val readings = status.plan.day(day)?.readings ?: continue
                val index = readings.indices.firstOrNull { !status.isDone(day, it) } ?: continue
                return status.plan to readings[index].start
            }
            return null
        }

    /** Starts listening at `ref`, or with null carries on where listening stopped (or, never
     *  having listened, from the place being read). false when it cannot play. */
    fun listenFromLink(ref: VerseRef?): Boolean {
        if (ref != null) return listening.start(ref)
        if (listening.isActive && listening.isPlaying) return true
        if (listening.resume()) return true
        if (listening.problem != null) return false
        return listening.start(position)
    }

    private fun planChapterFinished(chapter: ChapterRef, throughVerse: Int? = null) {
        if (planProgress.enrollments.isEmpty()) return
        val (next, changed) = planProgress.chapterFinished(chapter, throughVerse, readingPlans, now())
        if (changed.isNotEmpty()) setPlans(next)
    }

    private fun setPlans(next: PlanProgress) {
        if (next == planProgress) return
        planProgress = next
        io { next.save(files) }
        onPlansChange?.invoke()
    }

    // Old words

    /** Whether the page marks old words: the edition has a glossary and the setting is on. */
    val marksOldWords: Boolean get() = glossary != null && settings.markOldWords

    fun oldWord(word: String, ref: VerseRef): GlossaryEntry? = glossary?.entry(word, ref)

    /** The old words of a verse as the page marks them, each once, in order; empty when not marking. */
    fun oldWords(ref: VerseRef): List<Pair<String, GlossaryEntry>> {
        if (!marksOldWords) return emptyList()
        val verse = store.verse(ref) ?: return emptyList()
        val seen = HashSet<GlossaryEntry>()
        return text(verse).split(' ').mapNotNull { piece ->
            val word = piece.trim { !it.isLetter() }
            if (word.length < 2) return@mapNotNull null
            val entry = oldWord(word, ref) ?: return@mapNotNull null
            if (seen.add(entry)) word to entry else null
        }
    }

    // Text

    fun text(verse: Verse): String = verse.text(settings.modernLetters)
    fun chapter(ref: ChapterRef): Chapter? = store.chapter(ref)
    fun format(ref: VerseRef, short: Boolean = false): String = store.format(ref, short)
    fun format(ref: ChapterRef, short: Boolean = false): String = store.format(ref, short)

    /** Copy and Share text: the verse in quotes, then the reference and the edition. */
    fun citation(ref: VerseRef): String {
        val verse = store.verse(ref) ?: return format(ref)
        return "“${text(verse)}”\n${format(ref)} (${store.editionOf(ref.chapterRef)})"
    }

    // Highlights and bookmarks

    fun highlights(chapter: ChapterRef): Map<Int, HighlightColor> = library.highlights(chapter)
    fun highlightColor(ref: VerseRef): HighlightColor? = library.highlightColor(ref)
    fun highlight(ref: VerseRef, color: HighlightColor) = setLibrary(library.setHighlight(color, ref, now()), redraw = true)
    fun removeHighlight(ref: VerseRef) = setLibrary(library.removeHighlight(ref), redraw = true)

    fun isBookmarked(ref: VerseRef): Boolean = library.isBookmarked(ref)
    fun toggleBookmark(ref: VerseRef) = setLibrary(
        if (library.isBookmarked(ref)) library.removeBookmark(ref) else library.addBookmark(ref, now()), redraw = false,
    )
    fun removeBookmark(ref: VerseRef) = setLibrary(library.removeBookmark(ref), redraw = false)

    // My notes

    fun note(ref: VerseRef): PersonalNote? = library.note(ref)

    /** Saves at once. Redraws the page only when the verse gains or loses a note. */
    fun setNote(text: String, ref: VerseRef) {
        val had = library.note(ref) != null
        val next = library.setNote(text, ref, now())
        setLibrary(next, redraw = had != (next.note(ref) != null))
    }

    fun deleteNote(ref: VerseRef) = setNote("", ref)
    fun notedVerses(chapter: ChapterRef): Set<Int> = library.notedVerses(chapter)

    /** Plain text for Share: a title line, then per note the reference, the verse and the note. */
    fun myNotesExport(order: NoteOrder = NoteOrder.bibleOrder, title: String = "My notes, ${store.edition}"): String {
        val entries = library.notes(order).map { note ->
            buildList {
                add(format(note.ref))
                store.verse(note.ref)?.let { add("“${text(it)}”") }
                add(note.text)
            }.joinToString("\n")
        }
        return (listOf(title) + entries).joinToString("\n\n") + "\n"
    }

    companion object {
        const val BACK_STACK_LIMIT = 50
        /** A chapter open less than this before the page turns on was leafed through, not read. */
        const val MIN_READING_MS = 10_000L
        const val SETTINGS_FILE = "settings.json"
        const val STATE_FILE = "state.json"
        const val LIBRARY_FILE = "library.json"
    }
}
