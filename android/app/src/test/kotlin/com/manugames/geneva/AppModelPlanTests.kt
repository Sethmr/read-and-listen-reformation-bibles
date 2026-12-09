package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.Glossary
import com.manugames.geneva.core.GlossaryEntry
import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanProgress
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.PlanStatus
import com.manugames.geneva.core.ReadingPlan
import com.manugames.geneva.core.ReadingPlanCatalog
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The model feeding the reading plans (a port of GenevaCore's AppModelPlanTests). */
class AppModelPlanTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val store = BibleStore(DataSource.directory(resources))
    private val timing = TimingStore.of(store) { File(resources, it).isFile }
    private var clock = 1_000_000L

    private fun reading(vararg keys: String) = PlanReading(keys.map { PlanPart.parse(it)!! })

    /** Day 1: Genesis 1 and 2; day 2: Genesis 3; day 3: Psalm 119:1-24 and 119:25-48. */
    private val catalog = ReadingPlanCatalog("test", listOf(
        ReadingPlan("test", "r1", listOf(
            PlanDay(listOf(reading("GEN 1", "GEN 2"))),
            PlanDay(listOf(reading("GEN 3"))),
            PlanDay(listOf(reading("PSA 119:1-24"), reading("PSA 119:25-48"))),
        )),
        ReadingPlan("year", "r1", listOf(PlanDay(listOf(reading("EXO 1"))))),
    ))

    private fun model(dir: File? = Files.createTempDirectory("geneva-plans").toFile(), glossary: Glossary? = null) =
        AppModel(store, timing, SaveFiles(dir), now = { clock }, plans = catalog, glossary = glossary)

    private fun AppModel.status(id: String = "test"): PlanStatus = planStatus(readingPlan(id)!!)!!

    @Test fun knownPlansComeFirst() {
        assertEquals(listOf("year", "test"), model().readingPlans.map { it.id })
    }

    @Test fun aChapterReadToItsEndTicksItAndIsSaved() {
        val dir = Files.createTempDirectory("geneva-plans").toFile()
        val m = model(dir)
        m.startPlan(m.readingPlan("test")!!)
        m.go(VerseRef("GEN", 1, 1))
        clock += 60_000
        m.readerDidShow(VerseRef("GEN", 2, 1))
        assertTrue(m.status().isDone(1, 0, 0))
        assertFalse(m.status().isDone(1, 0, 1))
        assertEquals(listOf("GEN 1"), PlanProgress.load(SaveFiles(dir)).enrollment("test")!!.marks.map { it.part })
        // A relaunch reads it back.
        assertTrue(model(dir).status().isDone(1, 0, 0))
    }

    @Test fun leafingJumpsAndPausedPlansTickNothing() {
        val m = model()
        val plan = m.readingPlan("test")!!
        m.startPlan(plan)
        m.go(VerseRef("GEN", 1, 1))
        clock += 3_000
        m.readerDidShow(VerseRef("GEN", 2, 1))
        clock += 60_000
        m.go(VerseRef("GEN", 3, 1))
        assertEquals(0, m.status().finishedReadings)
        m.pausePlan(plan)
        clock += 60_000
        m.readerDidShow(VerseRef("GEN", 4, 1))
        assertEquals(0, m.status().finishedReadings)
        m.setPlanReading(true, plan, 2, 0)
        assertTrue(m.status().isDone(2, 0))
        assertNull(m.planStatus(m.readingPlan("year")!!))
    }

    @Test fun aPortionIsFinishedWhenAPageTurnsPastItsLastVerse() {
        val m = model()
        val plan = m.readingPlan("test")!!
        m.startPlan(plan)
        m.setPlanDay(true, plan, 1)
        m.setPlanDay(true, plan, 2)
        m.go(VerseRef("PSA", 119, 1))
        clock += 60_000
        m.readerDidShow(VerseRef("PSA", 119, 20))
        assertFalse(m.status().isDone(3, 0))
        clock += 60_000
        m.readerDidShow(VerseRef("PSA", 119, 25))
        assertTrue(m.status().isDone(3, 0))
        assertFalse(m.status().isDone(3, 1))
        m.readerDidShow(VerseRef("PSA", 119, 9))
        m.readerDidShow(VerseRef("PSA", 119, 49), hideControls = false)
        assertTrue(m.status().isFinished)
    }

    @Test fun pauseRestartAndDropAreSaved() {
        val dir = Files.createTempDirectory("geneva-plans").toFile()
        val m = model(dir)
        val plan = m.readingPlan("test")!!
        var changes = 0
        m.onPlansChange = { changes++ }
        m.startPlan(plan, firstDay = 2)
        m.setPlanReading(true, plan, 2, 0)
        m.pausePlan(plan)
        assertTrue(PlanProgress.load(SaveFiles(dir)).enrollment("test")!!.pausedAt != null)
        m.resumePlan(plan)
        m.restartPlan(plan)
        assertEquals(0, m.status().finishedReadings)
        assertEquals(2, m.status().enrollment.firstDay)
        m.dropPlan(plan)
        assertTrue(m.followedPlans.isEmpty())
        assertTrue(PlanProgress.load(SaveFiles(dir)).enrollments.isEmpty())
        assertEquals(6, changes)
    }

    @Test fun oldWordsNeedTheGlossaryAndTheSetting() {
        assertFalse(model().marksOldWords)
        val glossary = Glossary(listOf(
            GlossaryEntry(word = "beginning", meaning = "start", forms = listOf("beginning")),
            GlossaryEntry(word = "heaven", meaning = "sky", forms = listOf("heaven", "heauen")),
        ))
        val m = model(glossary = glossary)
        assertTrue(m.marksOldWords)
        assertEquals(listOf("beginning", "heaven"), m.oldWords(VerseRef("GEN", 1, 1)).map { it.first })
        val before = m.settings.layoutKey
        m.updateSettings { it.copy(markOldWords = false) }
        assertFalse(m.marksOldWords)
        assertTrue(m.oldWords(VerseRef("GEN", 1, 1)).isEmpty())
        assertNotEquals(before, m.settings.layoutKey)
    }

    @Test fun aBookOfOneChapterIsNamedAlone() {
        assertEquals("Jude", reading("JUD 1").format(store::book))
        assertEquals("2 Chronicles 9", reading("2CH 9").format(store::book))
    }
}
