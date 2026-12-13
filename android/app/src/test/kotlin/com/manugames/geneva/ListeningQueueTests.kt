package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.AudioPlaying
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.ListeningPosition
import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.PlanStatus
import com.manugames.geneva.core.ReadingPlan
import com.manugames.geneva.core.ReadingPlanCatalog
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.SleepTimer
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import java.nio.file.Files
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * "Listen to these readings": a plan's day played as one queue (docs/READING_PLANS.md, "Listening
 * to a day"). A port of GenevaCore's ListeningQueueTests (branch plans-12), run against the real
 * bundled voice instead of a fixture, so the times are read from the timing files.
 */
class ListeningQueueTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val store = BibleStore(DataSource.directory(resources))
    private val timing = TimingStore.of(store) { File(resources, it).isFile }
    private var clock = 1_000_000L
    private val player = FakePlayer()

    class FakePlayer : AudioPlaying {
        var loaded: String? = null
        var playing = false
        var ms = 0
        override fun load(file: String, title: String): Boolean {
            loaded = file
            ms = 0
            playing = false
            return true
        }
        override fun play(): Boolean { playing = true; return true }
        override fun pause() { playing = false }
        override fun seek(toMs: Int) { ms = toMs }
        override fun setRate(rate: Float) {}
        override val currentMs: Int get() = ms
        override var onTrackFinished: (() -> Unit)? = null

        /** The loaded track plays to its end. */
        fun finish(durationMs: Int) {
            ms = durationMs
            onTrackFinished?.invoke()
        }
    }

    private fun part(key: String) = PlanPart.parse(key)!!
    private fun reading(vararg keys: String) = PlanReading(keys.map(::part))

    /** Day 1: Genesis 1; Exodus 1; Genesis 2 (out of Bible order, so each part is a jump).
     *  Day 2: Genesis 1:1-3; Exodus 1. Day 3: Exodus 1 and Genesis 1 as one reading. */
    private val catalog = ReadingPlanCatalog("test", listOf(
        ReadingPlan("test", "r1", listOf(
            PlanDay(listOf(reading("GEN 1"), reading("EXO 1"), reading("GEN 2"))),
            PlanDay(listOf(reading("GEN 1:1-3"), reading("EXO 1"))),
            PlanDay(listOf(reading("EXO 1", "GEN 1"))),
        )),
        ReadingPlan("year", "r1", listOf(PlanDay(listOf(reading("EXO 1"))))),
    ))

    private fun model(dir: File? = Files.createTempDirectory("geneva-queue").toFile(), plans: ReadingPlanCatalog = catalog) =
        AppModel(store, timing, SaveFiles(dir), now = { clock }, plans = plans).also { it.listening.attach(player) }

    private fun AppModel.plan(id: String = "test"): ReadingPlan = readingPlan(id)!!
    private fun AppModel.status(id: String = "test"): PlanStatus = planStatus(plan(id))!!

    /** Starts following the test plan and listening to `day`. */
    private fun AppModel.listenTo(day: Int = 1) {
        if (planStatus(plan()) == null) startPlan(plan())
        assertTrue(canListen(plan(), day))
        assertTrue(listen(plan(), day, "Test, day $day"))
    }

    private fun duration(book: String, chapter: Int): Int = timing.track(timing.locate(VerseRef(book, chapter, 1))!!.track)!!.durationMs
    private fun startMs(ref: VerseRef): Int = timing.locate(ref)!!.startMs

    // The queue itself

    @Test fun aDayBecomesOneEntryPerPart() {
        val m = model()
        val queue = m.listeningQueue(m.plan(), 2, "Day 2")!!
        assertEquals(listOf("GEN 1:1-3", "EXO 1"), queue.entries.map { it.part })
        assertEquals(listOf("Genesis 1:1–3", "Exodus 1"), queue.entries.map { it.title })
        assertEquals(VerseRef("GEN", 1, 1), queue.entries[0].first)
        assertEquals(VerseRef("GEN", 1, 3), queue.entries[0].last)
        assertFalse(queue.entries[0].wholeChapter)
        assertTrue(queue.entries[1].wholeChapter)
        assertEquals(store.lastVerse(ChapterRef("EXO", 1)), queue.entries[1].last)
        assertNull(queue.entryIndex(VerseRef("GEN", 1, 4)))
        val three = m.listeningQueue(m.plan(), 3, "")!!
        assertEquals(listOf(listOf(0, 0), listOf(0, 1)), three.entries.map { listOf(it.reading, it.partIndex) })
        assertNull(m.listeningQueue(m.plan(), 9, ""))
    }

    @Test fun aQueueSurvivesBeingSavedAndAnUnreadableOneCostsOnlyItself() {
        val m = model()
        val queue = m.listeningQueue(m.plan(), 1, "Day 1")!!.at(2)
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
        val point = ListeningPosition(VerseRef("GEN", 2, 1), 1000, 1.25f, queue)
        assertEquals(point, json.decodeFromString(ListeningPosition.serializer(), json.encodeToString(ListeningPosition.serializer(), point)))
        // A file from before queues reads as it did.
        val old = """{"verse":{"book":"GEN","chapter":1,"verse":2},"ms":5600}"""
        assertNull(json.decodeFromString(ListeningPosition.serializer(), old).queue)
        val damaged = """{"verse":{"book":"GEN","chapter":1,"verse":2},"ms":5600,"queue":{"plan":"x","day":1,"entries":[]}}"""
        val read = json.decodeFromString(ListeningPosition.serializer(), damaged)
        assertNull(read.queue)
        assertEquals(VerseRef("GEN", 1, 2), read.verse)
        val unreadable = """{"verse":{"book":"GEN","chapter":1,"verse":2},"ms":5600,"queue":"nonsense"}"""
        assertNull(json.decodeFromString(ListeningPosition.serializer(), unreadable).queue)
    }

    // Playing a day

    @Test fun theDayPlaysPartAfterPartAndTicksEachAsItIsHeard() {
        val m = model()
        m.listenTo()
        val listening = m.listening
        assertEquals(VerseRef("GEN", 1, 1), listening.currentVerse)
        assertTrue(listening.isPlaying)
        assertEquals("Genesis 1", listening.nowPlayingTitle)
        assertEquals("Test, day 1", listening.nowPlayingAlbum)
        assertEquals(0, listening.queue?.index)

        // Genesis 1 plays to its end: ticked, and the narration goes to Exodus 1, not Genesis 2.
        player.finish(duration("GEN", 1))
        assertTrue(m.status().isDone(1, 0))
        assertEquals(VerseRef("EXO", 1, 1), listening.currentVerse)
        assertTrue(listening.isPlaying && player.playing)
        assertEquals("EXO-001", player.loaded)
        assertEquals(0, player.ms) // from its heading
        assertEquals("Exodus 1", listening.nowPlayingTitle)

        player.finish(duration("EXO", 1))
        assertTrue(m.status().isDone(1, 1))
        assertEquals(VerseRef("GEN", 2, 1), listening.currentVerse)

        // The last part: the day is done and the narration stops at what follows, paused, with
        // the session still open and ordinary listening from there.
        player.finish(duration("GEN", 2))
        assertTrue(m.status().isDone(1))
        assertTrue(listening.isActive)
        assertFalse(listening.isPlaying)
        assertNull(listening.queue)
        assertEquals(VerseRef("GEN", 3, 1), listening.currentVerse)
        // Each part ticked once, in this plan only where it belongs.
        assertEquals(listOf("EXO 1", "GEN 1", "GEN 2"), m.status().enrollment.marks.map { it.part }.sorted())
    }

    @Test fun aPortionEndsWhereTheNextVerseBegins() {
        val m = model()
        m.listenTo(2)
        val listening = m.listening
        assertEquals("Genesis 1:1–3", listening.nowPlayingTitle)
        player.ms = startMs(VerseRef("GEN", 1, 4)) - 300 // verse 3's last words
        listening.tick()
        assertEquals(VerseRef("GEN", 1, 3), listening.currentVerse)
        assertFalse(m.status().isDone(2, 0))
        player.ms = startMs(VerseRef("GEN", 1, 4)) // verse 4's lead-in: verse 4 is not today's
        listening.tick()
        assertTrue(m.status().isDone(2, 0))
        assertEquals(VerseRef("EXO", 1, 1), listening.currentVerse)
        assertEquals("EXO-001", player.loaded)
    }

    @Test fun aPartOfOneReadingRunsOnIntoTheNext() {
        val m = model()
        m.listenTo(3)
        player.finish(duration("EXO", 1))
        assertTrue(m.status().isDone(3, 0, 0))
        assertFalse(m.status().isDone(3, 0, 1))
        assertEquals(VerseRef("GEN", 1, 1), m.listening.currentVerse)
        assertTrue(m.listening.isPlaying)
        player.finish(duration("GEN", 1))
        assertTrue(m.status().isDone(3))
    }

    @Test fun theSameChapterCountsInTheOtherPlansFollowed() {
        val m = model()
        m.startPlan(m.plan("year"))
        m.listenTo()
        player.finish(duration("GEN", 1))
        assertFalse(m.status("year").isDone(1))
        player.finish(duration("EXO", 1)) // Exodus 1, also the year plan's first day
        assertTrue(m.status("year").isDone(1))
    }

    @Test fun aPausedPlanIsNotTickedByListening() {
        val m = model()
        m.startPlan(m.plan())
        m.pausePlan(m.plan())
        m.listenTo()
        player.finish(duration("GEN", 1))
        assertFalse(m.status().isDone(1, 0))
        assertEquals(VerseRef("EXO", 1, 1), m.listening.currentVerse) // the day still plays on
    }

    // Next and previous (lock screen, Android Auto)

    @Test fun nextAndPreviousMoveWithinTheDayAndTickNothing() {
        val m = model()
        m.listenTo()
        val listening = m.listening
        assertTrue(listening.canGoToNext)
        listening.nextChapter()
        assertEquals(VerseRef("EXO", 1, 1), listening.currentVerse)
        assertEquals(1, listening.queue?.index)
        assertTrue(listening.isPlaying)
        listening.nextChapter()
        assertEquals(VerseRef("GEN", 2, 1), listening.currentVerse)
        assertFalse(listening.canGoToNext)
        listening.nextChapter() // nothing after the last part
        assertEquals(VerseRef("GEN", 2, 1), listening.currentVerse)

        // Some way into a part, previous goes back to its start; at its start, to the part before.
        player.ms = timing.wordStartMs(VerseRef("GEN", 2, 2), 1)!! + 50
        listening.tick()
        assertEquals(VerseRef("GEN", 2, 2), listening.currentVerse)
        listening.previousChapter()
        assertEquals(VerseRef("GEN", 2, 1), listening.currentVerse)
        assertEquals(2, listening.queue?.index)
        listening.previousChapter()
        assertEquals(VerseRef("EXO", 1, 1), listening.currentVerse)
        assertEquals(1, listening.queue?.index)
        listening.previousChapter()
        listening.previousChapter()
        assertEquals(VerseRef("GEN", 1, 1), listening.currentVerse)
        assertEquals(0, listening.queue?.index)
        assertEquals(0, m.status().finishedReadings)
    }

    @Test fun aVerseSkipStaysInTheDay() {
        val m = model()
        m.listenTo(2)
        val listening = m.listening
        listening.skipVerse(2)
        assertEquals(VerseRef("GEN", 1, 3), listening.currentVerse)
        listening.skipVerse(1) // Genesis 1:4 is not today's: on to Exodus 1
        assertEquals(VerseRef("EXO", 1, 1), listening.currentVerse)
        assertEquals(1, listening.queue?.index)
        listening.skipVerse(-1)
        assertEquals(VerseRef("GEN", 1, 3), listening.currentVerse)
        assertEquals(0, listening.queue?.index)
        assertEquals(0, m.status().finishedReadings)
    }

    @Test fun aSeekOutOfTheDayOrAnOrdinaryStartLeavesIt() {
        val m = model()
        m.listenTo(2)
        m.listening.seek(startMs(VerseRef("GEN", 1, 5)) + 100)
        assertNull(m.listening.queue)
        assertTrue(m.listening.isActive)

        m.listenTo(1)
        assertNotNull(m.listening.queue)
        m.listening.start(VerseRef("REV", 22, 20)) // "Listen from here"
        assertNull(m.listening.queue)
    }

    // Resuming

    @Test fun listeningAgainStartsAtTheFirstPartNotDone() {
        val m = model()
        m.startPlan(m.plan())
        m.setPlanReading(true, m.plan(), 1, 0)
        m.listenTo()
        assertEquals(VerseRef("EXO", 1, 1), m.listening.currentVerse)
        assertEquals(1, m.listening.queue?.index)
        // A day all done plays again from its start.
        m.setPlanDay(true, m.plan(), 1)
        m.listenTo()
        assertEquals(VerseRef("GEN", 1, 1), m.listening.currentVerse)
    }

    @Test fun listeningAgainCarriesOnWhereTheDayWasLeft() {
        val dir = Files.createTempDirectory("geneva-queue").toFile()
        val m = model(dir)
        m.listenTo()
        player.finish(duration("GEN", 1))
        // Part way into Exodus 1:2.
        val into = startMs(VerseRef("EXO", 1, 2)) + 600
        player.ms = into
        m.listening.tick()
        assertEquals(VerseRef("EXO", 1, 2), m.listening.currentVerse)
        m.listening.stop()
        assertNull(m.listening.queue)
        assertEquals(1, m.listening.resumePoint?.queue?.index)

        m.listenTo()
        assertEquals(VerseRef("EXO", 1, 2), m.listening.currentVerse)
        assertEquals(into, player.ms)
        m.listening.stop()
        m.saveNow()

        // After a relaunch: the plan's button and the lock screen's play both carry on there.
        val again = model(dir)
        again.listenTo()
        assertEquals(VerseRef("EXO", 1, 2), again.listening.currentVerse)
        assertEquals(into, player.ms)
        assertEquals(1, again.listening.queue?.index)
        again.listening.stop()
        assertTrue(again.listening.resume())
        assertEquals("test", again.listening.queue?.plan)
        assertEquals(VerseRef("EXO", 1, 2), again.listening.currentVerse)
        player.finish(duration("EXO", 1))
        assertTrue(again.status().isDone(1, 1))
        assertEquals(VerseRef("GEN", 2, 1), again.listening.currentVerse)
    }

    @Test fun aPlaceInAnotherDayIsNotResumed() {
        val m = model()
        m.listenTo(3) // Exodus 1 is in day 3 too
        player.ms = startMs(VerseRef("EXO", 1, 2)) + 600
        m.listening.tick()
        m.listening.stop()
        m.listenTo(1)
        assertEquals(VerseRef("GEN", 1, 1), m.listening.currentVerse)
    }

    @Test fun theEndOfChapterTimerStopsBetweenParts() {
        val m = model()
        m.listenTo()
        m.listening.chooseSleepTimer(SleepTimer.EndOfChapter)
        player.finish(duration("GEN", 1))
        assertTrue(m.status().isDone(1, 0))
        assertEquals(VerseRef("EXO", 1, 1), m.listening.currentVerse)
        assertFalse(m.listening.isPlaying)
        assertEquals(1, m.listening.queue?.index)
        assertTrue(m.listening.resume())
        assertTrue(m.listening.isPlaying)
        assertEquals(1, m.listening.queue?.index)
    }

    @Test fun aDayWithNoRecordingCannotBeListenedTo() {
        val plans = ReadingPlanCatalog("test", listOf(ReadingPlan("test", "r1", listOf(PlanDay(listOf(reading("MAT 1")))))))
        val m = AppModel(store, TimingStore.of(store) { it != "timing-MAT.json" && File(resources, it).isFile }, SaveFiles(null), plans = plans)
        m.listening.attach(player)
        assertFalse(m.canListen(m.plan(), 1))
        assertFalse(m.listen(m.plan(), 1, ""))
        assertNotNull(m.listening.problem)
        assertFalse(m.listening.isActive)
        assertNull(m.listening.queue)
    }
}
