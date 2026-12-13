package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.RatingGate
import com.manugames.geneva.core.RatingRecord
import com.manugames.geneva.core.ReadingState
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import java.nio.file.Files
import java.time.ZoneId
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** When the app may ask for a rating: a port of GenevaCore's RatingGateTests, same rule. */
class RatingGateTests {
    private val zone = ZoneId.of("UTC")
    private val day = 86_400_000L
    private val minute = 60_000L
    /** 2026-12-08 09:00 UTC. */
    private val start = 1_796_720_400_000L

    private fun ch(n: Int) = ChapterRef("GEN", n)

    @Test fun neverInTheFirstVisitNorOnTheFirstDay() {
        val gate = RatingGate()
        gate.cameToFront(start)
        for (n in 1..3) assertTrue(gate.chapterRead(ch(n), 60_000))
        assertFalse(gate.mayAsk("1.0", start + 10 * minute, zone))
        // Away for an hour, back the same day: a new visit, but on the first day.
        gate.wentAway(start + 20 * minute)
        gate.cameToFront(start + 80 * minute)
        assertFalse(gate.mayAsk("1.0", start + 81 * minute, zone))
        // The next day.
        gate.wentAway(start + 90 * minute)
        gate.cameToFront(start + day)
        assertTrue(gate.mayAsk("1.0", start + day, zone))
    }

    @Test fun aLookAtAnotherAppAndBackIsTheSameVisit() {
        val gate = RatingGate()
        gate.cameToFront(start)
        gate.wentAway(start + day - 10 * minute)
        gate.cameToFront(start + day + 5 * minute) // past midnight, but back within 30 minutes
        for (n in 1..3) gate.chapterRead(ch(n), 60_000)
        assertFalse(gate.mayAsk("1.0", start + day + 6 * minute, zone))
    }

    @Test fun threeDifferentChaptersReadForTenSecondsOrHeard() {
        val gate = RatingGate()
        gate.cameToFront(start)
        gate.wentAway(start + minute)
        gate.cameToFront(start + day)
        assertFalse(gate.chapterRead(ch(1), 9_999))
        assertTrue(gate.chapterRead(ch(1), 10_000))
        gate.chapterRead(ch(1), 60_000)
        gate.chapterHeard(ch(2))
        assertFalse(gate.mayAsk("1.0", start + day, zone))
        gate.chapterHeard(ch(3))
        assertEquals(listOf(ch(1), ch(2), ch(3)), gate.record.finished)
        assertTrue(gate.mayAsk("1.0", start + day, zone))
    }

    @Test fun onceAVersionAndNeverWithin120Days() {
        val gate = RatingGate(RatingRecord(firstUse = start - 10 * day, finished = listOf(ch(1), ch(2), ch(3))))
        gate.cameToFront(start)
        assertTrue(gate.mayAsk("1.0", start, zone))
        gate.asked("1.0", start)
        assertTrue(gate.record.finished.isEmpty())
        for (n in 4..6) gate.chapterHeard(ch(n))
        assertFalse(gate.mayAsk("1.0", start + 200 * day, zone))
        assertFalse(gate.mayAsk("1.1", start + 119 * day, zone))
        assertTrue(gate.mayAsk("1.1", start + 120 * day, zone))
    }

    @Test fun nothingCountsOutsideAVisit() {
        val gate = RatingGate()
        assertFalse(gate.chapterRead(ch(1), 60_000))
        gate.chapterHeard(ch(2))
        assertTrue(gate.record.finished.isEmpty())
    }

    @Test fun theRecordIsSavedWithThePlaceAndADamagedOneCostsOnlyItself() {
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
        val state = ReadingState(VerseRef("JHN", 3, 16), rating = RatingRecord(firstUse = start, finished = listOf(ch(1))))
        assertEquals(state, json.decodeFromString(ReadingState.serializer(), json.encodeToString(ReadingState.serializer(), state)))
        val damaged = """{"position":{"book":"JHN","chapter":3,"verse":16},"rating":{"firstUse":"yesterday"}}"""
        val read = json.decodeFromString(ReadingState.serializer(), damaged)
        assertEquals(VerseRef("JHN", 3, 16), read.position)
        assertNull(read.rating)
    }

    @Test fun theModelCountsAPageTurnedByHandIntoTheNextChapterAndOffersAMoment() {
        val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
        val store = BibleStore(DataSource.directory(resources))
        val timing = TimingStore.of(store) { File(resources, it).isFile }
        var clock = start
        val dir = Files.createTempDirectory("geneva-rating").toFile()
        fun model() = AppModel(store, timing, SaveFiles(dir), now = { clock }, appVersion = "1.0", zone = { zone })
        val first = model()
        first.appCameToFront()
        first.appWentAway()
        first.saveNow()
        clock += day
        val m = model()
        m.appCameToFront()
        m.go(VerseRef("GEN", 1, 1))
        for (n in 1..3) {
            clock += 5_000
            m.readerDidShow(VerseRef("GEN", n + 1, 1)) // leafed through: not counted
        }
        assertTrue(m.chaptersFinishedForRating.isEmpty())
        for (n in 4..6) {
            clock += 60_000
            m.readerDidShow(VerseRef("GEN", n + 1, 1))
        }
        assertEquals(listOf(ch(4), ch(5), ch(6)), m.chaptersFinishedForRating)
        assertEquals(1, m.ratingMoment)
        assertTrue(m.canAskForRatingNow)
        m.ratingWasAsked()
        assertFalse(m.canAskForRatingNow)
        m.saveNow()
        // Remembered after a relaunch.
        val again = model()
        again.appCameToFront()
        assertFalse(again.canAskForRatingNow)
    }
}
