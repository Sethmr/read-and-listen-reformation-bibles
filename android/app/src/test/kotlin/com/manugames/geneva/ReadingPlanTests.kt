package com.manugames.geneva

import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanDrop
import com.manugames.geneva.core.PlanMark
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanProgress
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.PlanSlot
import com.manugames.geneva.core.ReadingPlan
import com.manugames.geneva.core.ReadingPlanCatalog
import com.manugames.geneva.core.SaveFiles
import java.io.File
import java.nio.file.Files
import java.time.LocalDate
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reading plans: the data from tools/build_plans.py and the progress rules. The Swift twin is ReadingPlanTests.swift. */
class ReadingPlanTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val repo = resources.absoluteFile.parentFile!!.parentFile!!
    private val store = BibleStore(DataSource.directory(resources))
    private val english = ReadingPlanCatalog.decode(File(repo, "Geneva/Resources/reading-plans.json").readText())!!
    private val utc = ZoneOffset.UTC

    private fun at(day: Int, hour: Int = 9): Long =
        LocalDate.of(2027, 1, 1).atStartOfDay(utc).toInstant().toEpochMilli() + day * 86_400_000L + hour * 3_600_000L

    private fun plan(days: List<List<String>>, id: String = "test") =
        ReadingPlan(id, "r1", days.map { d -> PlanDay(d.map { r -> PlanReading(r.split("|").map { PlanPart.parse(it)!! }) }) })

    private val tenDays = plan((1..10).map { listOf("GEN $it") })
    private fun ch(book: String, chapter: Int) = ChapterRef(book, chapter)
    private fun started(p: ReadingPlan = tenDays, firstDay: Int = 1) = PlanProgress().start(p, firstDay, at(0))
    private fun PlanProgress.finish(c: ChapterRef, through: Int? = null, p: ReadingPlan = tenDays, date: Long = at(0)) =
        chapterFinished(c, through, listOf(p), date).first

    // The data

    @Test fun partKeysReadAndWriteBack() {
        for (key in listOf("GEN 1", "PSA 119:1-24", "1JN 4", "EXO 12:22-51")) assertEquals(key, PlanPart.parse(key)?.key)
        for (bad in listOf("GEN", "GEN x", "GEN 0", "PSA 119:24-1", "PSA 119:1", "PSA 119:1-2-3", " GEN 1", "GEN 1 2")) {
            assertNull(bad, PlanPart.parse(bad))
        }
    }

    @Test fun theEnglishPlansAreAllThere() {
        assertEquals(listOf("year 365", "nt90 90", "psalms-proverbs 31", "gospels30 30", "mcheyne 365"),
            english.plans.map { "${it.id} ${it.dayCount}" })
        assertEquals(ReadingPlan.known, english.plans.map { it.id })
    }

    @Test fun everyPartIsARealPlaceInTheText() {
        for (p in english.plans) for (day in p.days) for (part in day.parts) {
            val book = store.book(part.book)
            assertNotNull("${p.id} $part", book)
            val count = book!!.verseCounts.getOrNull(part.chapter - 1)
            assertNotNull("${p.id} $part", count)
            part.verses?.let { assertTrue("${p.id} $part", it.last <= count!!) }
        }
    }

    @Test fun theYearReadsEveryChapterOnceInOrder() {
        val parts = english.plan("year")!!.days.flatMap { it.parts }
        assertEquals(1189, parts.size)
        assertEquals(parts.sorted(), parts)
        assertEquals(1189, parts.toSet().size)
    }

    @Test fun mcheyneMatchesTheCalendar() {
        val m = english.plan("mcheyne")!!
        val books = store::book
        assertEquals("Genesis 1; Matthew 1; Ezra 1; Acts 1", m.day(1)!!.format(books))
        assertEquals("Exodus 11:1–12:21; Luke 14; Job 29; 1 Corinthians 15", m.day(59)!!.format(books))
        assertEquals("Exodus 12:22–51", m.day(60)!!.readings[0].format(books))
        assertEquals("Isaiah 9:8–10:4", m.day(131)!!.readings[2].format(books))
        assertEquals("Psalm 119:1–24", m.day(173)!!.readings[1].format(books))
        assertEquals("Jeremiah 36, 45", m.day(220)!!.readings[2].format(books))
        assertEquals("2 Chronicles 36; Revelation 22; Malachi 4; John 21", m.day(365)!!.format(books))
        assertEquals("Psalms 58–59", m.day(131)!!.readings[1].format(books))
        assertEquals("Deuteronomy 27:1–28:19", m.day(173)!!.readings[0].format(books))
    }

    @Test fun mcheyneDaysFollowTheMonths() {
        val m = english.plan("mcheyne")!!
        assertEquals(1, m.calendarDay(LocalDate.of(2027, 1, 1)))
        assertEquals(60, m.calendarDay(LocalDate.of(2027, 3, 1)))
        assertEquals(59, m.calendarDay(LocalDate.of(2028, 2, 29)))
        assertEquals(60, m.calendarDay(LocalDate.of(2028, 3, 1)))
        assertEquals(365, m.calendarDay(LocalDate.of(2027, 12, 31)))
        assertNull(english.plan("year")!!.calendarDay(LocalDate.of(2027, 1, 1)))
    }

    @Test fun aFileThisVersionCannotReadGivesNoPlans() {
        assertNull(ReadingPlanCatalog.decode("{}"))
        assertNull(ReadingPlanCatalog.decode("""{"schemaVersion":2,"edition":"x","plans":[]}"""))
        val mixed = """{"schemaVersion":1,"edition":"x","plans":[{"id":"a","revision":"1","days":[[["GEN 1"]]]},{"id":"b","revision":"1","days":[[["GEN one"]]]}]}"""
        assertEquals(listOf("a"), ReadingPlanCatalog.decode(mixed)?.plans?.map { it.id })
    }

    @Test fun theSpanishEditionHasItsOwnPlans() {
        val folder = File(repo, "Editions/reinavalera/Bundle")
        val file = File(repo, "Editions/reinavalera/Bundle/reading-plans.json")
        if (!File(folder, "bible-index.json").isFile || !file.isFile) return
        val spanish = BibleStore(DataSource.directory(folder))
        val plans = ReadingPlanCatalog.decode(file.readText())!!
        assertEquals("Reina-Valera 1865", plans.edition)
        for (p in plans.plans) for (day in p.days) for (part in day.parts) {
            val count = spanish.book(part.book)!!.verseCounts[part.chapter - 1]
            part.verses?.let { assertTrue("${p.id} $part", it.last <= count) }
        }
    }

    // Progress

    @Test fun finishingTheDaysChapterMovesTheReaderOn() {
        val start = started()
        assertEquals(1, start.status(tenDays)!!.currentDay)
        val (progress, changed) = start.chapterFinished(ch("GEN", 1), null, listOf(tenDays), at(0))
        assertEquals(listOf("test"), changed)
        val status = progress.status(tenDays)!!
        assertTrue(status.isDone(1))
        assertEquals(2, status.currentDay)
        assertEquals(0.1, status.fraction, 1e-9)
    }

    @Test fun missingDaysIsNeverFailure() {
        val status = started().status(tenDays)!!
        assertEquals(1, status.currentDay)
        assertEquals(0, status.daysAhead(at(30), utc))
        assertTrue(status.openDaysBehind.isEmpty())
    }

    @Test fun readingALittleAheadCountsButNotFarAhead() {
        var progress = started().finish(ch("GEN", 9))
        assertEquals(0, progress.status(tenDays)!!.finishedReadings)
        progress = progress.finish(ch("GEN", 3))
        assertTrue(progress.status(tenDays)!!.isDone(3))
        assertEquals(4, progress.status(tenDays)!!.currentDay)
        progress = progress.finish(ch("GEN", 9))
        assertTrue(progress.status(tenDays)!!.isDone(9))
    }

    @Test fun aDayLeftOpenDoesNotHoldTheReaderBack() {
        var progress = started()
        for (c in listOf(1, 3, 4)) progress = progress.finish(ch("GEN", c), date = at(c))
        var status = progress.status(tenDays)!!
        assertEquals(5, status.currentDay)
        assertEquals(2, status.firstOpenDay)
        assertEquals(listOf(2), status.openDaysBehind)
        for (c in 5..10) progress = progress.finish(ch("GEN", c), date = at(c))
        assertEquals(2, progress.status(tenDays)!!.currentDay)
        progress = progress.finish(ch("GEN", 2), date = at(11))
        status = progress.status(tenDays)!!
        assertTrue(status.isFinished)
        assertNull(status.currentDay)
        assertEquals(at(11), status.finishedOn)
    }

    @Test fun partsOfAChapterNeedTheirVerses() {
        val psalm = plan(listOf(listOf("PSA 119:1-24"), listOf("PSA 119:25-48"), listOf("PSA 119:49-72")))
        var progress = started(psalm).finish(ch("PSA", 119), 20, psalm)
        assertFalse(progress.status(psalm)!!.isDone(1))
        progress = progress.finish(ch("PSA", 119), 24, psalm)
        assertTrue(progress.status(psalm)!!.isDone(1))
        assertFalse(progress.status(psalm)!!.isDone(2))
        progress = progress.finish(ch("PSA", 119), null, psalm)
        assertTrue(progress.status(psalm)!!.isFinished)
        assertEquals(0, started().finish(ch("GEN", 1), 10).status(tenDays)!!.finishedReadings)
    }

    @Test fun mcheyneTicksThisWeeksPsalmNotTheOneMonthsAway() {
        val m = english.plan("mcheyne")!!
        val progress = PlanProgress().start(m, 182, at(0)).finish(ch("PSA", 127), p = m)
        assertEquals(listOf(PlanSlot("PSA 127", 1)), progress.enrollment("mcheyne")!!.marks.map { it.slot })
        val status = progress.status(m)!!
        assertTrue(status.isDone(182, 1, 1))
        assertFalse(status.isDone(182, 1))
    }

    @Test fun aRunCanBeginPartWayAndGoRound() {
        var progress = started(firstDay = 9)
        assertEquals(listOf(9, 10, 1, 2, 3, 4, 5, 6, 7, 8), progress.status(tenDays)!!.runOrder)
        assertEquals(9, progress.status(tenDays)!!.currentDay)
        progress = progress.finish(ch("GEN", 9)).finish(ch("GEN", 10))
        assertEquals(1, progress.status(tenDays)!!.currentDay)
        assertEquals(1, progress.status(tenDays)!!.calendarDay(at(2), utc))
    }

    @Test fun pausingStopsAutomaticTicksAndTheCalendar() {
        var progress = started().pause("test", at(1)).finish(ch("GEN", 1), date = at(2))
        assertEquals(0, progress.status(tenDays)!!.finishedReadings)
        progress = progress.setReading(true, tenDays, 1, 0, at(2))
        assertTrue(progress.status(tenDays)!!.isDone(1))
        assertEquals(2, progress.status(tenDays)!!.calendarDay(at(11), utc))
        progress = progress.resume("test", at(11))
        assertFalse(progress.enrollment("test")!!.isPaused)
        assertEquals(2, progress.status(tenDays)!!.calendarDay(at(11), utc))
        assertEquals(3, progress.status(tenDays)!!.calendarDay(at(12), utc))
    }

    @Test fun aheadOfTheCalendarIsCounted() {
        var progress = started()
        for (d in 1..3) progress = progress.setReading(true, tenDays, d, 0, at(0))
        assertEquals(2, progress.status(tenDays)!!.daysAhead(at(0), utc))
        assertEquals(0, progress.status(tenDays)!!.daysAhead(at(5), utc))
    }

    @Test fun restartDropAndUntick() {
        var progress = started().setDay(true, tenDays, 1, at(0)).restart(tenDays, date = at(3))
        assertEquals(0, progress.status(tenDays)!!.finishedReadings)
        assertEquals(at(3), progress.enrollment("test")!!.started)
        progress = progress.setReading(true, tenDays, 2, 0, at(4)).setReading(false, tenDays, 2, 0, at(5))
        assertEquals(listOf(PlanMark("GEN 2", 1, at(5))), progress.enrollment("test")!!.cleared)
        progress = progress.drop("test", at(6))
        assertNull(progress.enrollment("test"))
        assertEquals(listOf(PlanDrop("test", at(6))), progress.drops)
    }

    @Test fun severalPlansAtOnce() {
        val gospels = english.plan("gospels30")!!
        val m = english.plan("mcheyne")!!
        val (progress, changed) = PlanProgress().start(gospels, 1, at(0)).start(m, 1, at(0))
            .chapterFinished(ch("MAT", 1), null, listOf(gospels, m), at(0))
        assertEquals(listOf("gospels30", "mcheyne"), changed)
        assertTrue(progress.status(m)!!.isDone(1, 1))
    }

    // The file

    @Test fun savesAndLoads() {
        val files = SaveFiles(Files.createTempDirectory("plans").toFile())
        assertEquals(PlanProgress(), PlanProgress.load(files))
        val progress = started().finish(ch("GEN", 1)).pause("test", at(1))
        assertTrue(progress.save(files))
        assertEquals(progress, PlanProgress.load(files))
    }

    @Test fun aDamagedEntryCostsOnlyThatEntry() {
        val text = """{"schemaVersion":1,"enrollments":[
          {"plan":"year","started":100,"marks":[{"part":"GEN 1","n":1,"date":100},{"part":"GEN 1","n":1,"date":101},{"part":"GEN 2","n":0,"date":1}],"futureField":true},
          {"started":5},
          {"plan":"nt90","started":"not a date"},
          {"plan":"gospels30","started":200,"firstDay":"x","pausedAt":"x"}
        ]}"""
        val progress = PlanProgress.decode(text)!!
        assertEquals(listOf("year", "gospels30"), progress.enrollments.map { it.plan })
        assertEquals(listOf(PlanSlot("GEN 1", 1)), progress.enrollment("year")!!.marks.map { it.slot })
        assertEquals(1, progress.enrollment("year")!!.firstDay)
        assertFalse(progress.enrollment("gospels30")!!.isPaused)
    }

    @Test fun aNewerFileIsSetAside() {
        val dir = Files.createTempDirectory("plans").toFile()
        File(dir, PlanProgress.FILE_NAME).writeText("""{"schemaVersion":9,"enrollments":[]}""")
        assertEquals(PlanProgress(), PlanProgress.load(SaveFiles(dir)))
        assertTrue(File(dir, PlanProgress.FILE_NAME + ".unreadable").isFile)
    }

    // Merging two copies

    @Test fun twoDevicesKeepEveryTick() {
        val phone = started().finish(ch("GEN", 1), date = at(1))
        val pad = started().finish(ch("GEN", 2), date = at(1, 20))
        val a = phone.merge(pad)
        val b = pad.merge(phone)
        assertEquals(a, b)
        assertEquals(2, a.status(tenDays)!!.finishedReadings)
        assertEquals(a, a.merge(b))
    }

    @Test fun aTickAndItsTakingBackAreSettledByDate() {
        var phone = started().setReading(true, tenDays, 1, 0, at(1))
        val pad = started().merge(phone).setReading(false, tenDays, 1, 0, at(2))
        var a = phone.merge(pad)
        assertEquals(a, pad.merge(phone))
        assertFalse(a.status(tenDays)!!.isDone(1))
        phone = phone.setReading(true, tenDays, 1, 0, at(3))
        a = a.merge(phone)
        assertTrue(a.status(tenDays)!!.isDone(1))
    }

    @Test fun theLaterRunWinsAndADropRemovesOnlyOlderRuns() {
        var phone = started().setDay(true, tenDays, 1, at(1))
        val pad = started().restart(tenDays, date = at(2))
        val a = phone.merge(pad)
        assertEquals(at(2), a.enrollment("test")!!.started)
        assertEquals(0, a.status(tenDays)!!.finishedReadings)
        phone = phone.drop("test", at(3))
        val b = pad.merge(phone)
        assertNull(b.enrollment("test"))
        val c = b.start(tenDays, 1, at(4))
        assertEquals(at(4), phone.merge(c).enrollment("test")!!.started)
    }

    @Test fun pauseComesFromTheCopyChangedLast() {
        val phone = started().pause("test", at(1))
        val pad = started().pause("test", at(2)).resume("test", at(3))
        assertEquals(phone.merge(pad), pad.merge(phone))
        assertFalse(phone.merge(pad).enrollment("test")!!.isPaused)
    }
}
