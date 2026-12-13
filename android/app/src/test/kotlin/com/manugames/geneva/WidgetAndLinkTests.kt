package com.manugames.geneva

import com.manugames.geneva.core.AppLink
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.ReadingPlan
import com.manugames.geneva.core.ReadingPlanCatalog
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.Theme
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import com.manugames.geneva.core.WidgetContent
import com.manugames.geneva.core.WidgetPlace
import com.manugames.geneva.core.WidgetPlan
import com.manugames.geneva.core.WidgetReading
import com.manugames.geneva.core.WidgetSnapshot
import java.io.File
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The widget's snapshot and words, and the app's links (ports of iOS WidgetSnapshotTests). */
class WidgetAndLinkTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val store = BibleStore(DataSource.directory(resources))
    private val timing = TimingStore.of(store) { File(resources, it).isFile }
    private val zone = ZoneId.of("UTC")
    private var clock = 1_800_000_000_000L
    private val words = WidgetContent.Words("Today's reading", "Read today", "Reading", "Listen", "Continue")
    private val scheme = "com.manugames.geneva"

    private fun reading(vararg keys: String) = PlanReading(keys.map { PlanPart.parse(it)!! })
    private val catalog = ReadingPlanCatalog("test", listOf(
        ReadingPlan("test", "r1", listOf(
            PlanDay(listOf(reading("REV 9"), reading("HAG 1"), reading("JHN 19"))),
            PlanDay(listOf(reading("GEN 1"))),
        )),
    ))

    private fun model() = AppModel(store, timing, SaveFiles(null), now = { clock }, plans = catalog)
    private fun snapshot(m: AppModel) = WidgetSnapshot.of(m, { "Test plan" }, { _, day -> "Day $day" })
    private fun content(m: AppModel) = WidgetContent(snapshot(m), clock, zone, words, scheme)

    @Test fun withNoPlanTheWidgetShowsThePlaceBeingRead() {
        val m = model()
        m.go(VerseRef("PSA", 23, 1))
        val c = content(m)
        assertEquals("Reading", c.label)
        assertEquals("Psalm 23", c.title)
        assertTrue(c.subtitle.startsWith("A Psalme of David. The Lord is my shepheard"))
        assertEquals("com.manugames.geneva://read?ref=PSA.23.1", c.openLink)
        assertEquals("com.manugames.geneva://listen", c.listenLink)
        assertEquals("Listen", c.listenLabel)
        assertTrue(c.readings.isEmpty())
        assertEquals(Theme.night, c.snapshot.theme)
    }

    @Test fun aPlanBeingReadShowsItsNextReadingAndTheDay() {
        val m = model()
        m.startPlan(m.readingPlan("test")!!)
        m.setPlanReading(true, m.readingPlan("test")!!, 1, 0)
        val c = content(m)
        assertEquals("Today's reading", c.label)
        assertEquals("Haggai 1", c.title)
        assertEquals("Day 1 · Test plan", c.subtitle)
        assertEquals("com.manugames.geneva://read?ref=HAG.1.1", c.openLink)
        assertEquals("com.manugames.geneva://listen?ref=HAG.1.1", c.listenLink)
        assertEquals(listOf(true, false, false), c.readings.map { it.done })
    }

    @Test fun aDayFinishedReadsReadTodayAndAPausedPlanShowsThePlace() {
        val m = model()
        val plan = m.readingPlan("test")!!
        m.startPlan(plan)
        m.setPlanDay(true, plan, 1)
        m.go(VerseRef("JHN", 3, 16))
        // The plan has moved on to day 2, still due: Genesis 1.
        assertEquals("Genesis 1", content(m).title)
        // The whole plan finished: nothing is due and nothing asks to be read.
        m.setPlanDay(true, plan, 2)
        assertEquals("Reading", content(m).label)
        assertEquals("John 3", content(m).title)
        m.listening.attach(ListeningQueueTests.FakePlayer())
        m.listening.start(VerseRef("ROM", 8, 28))
        m.listening.stop()
        assertEquals("Continue", content(m).listenLabel)
        m.pausePlan(plan)
        assertEquals("John 3", content(m).title)
    }

    @Test fun aDayWithNothingLeftReadsReadTodayUntilMidnight() {
        val place = WidgetPlace(VerseRef("JHN", 3, 16), "John 3:16", "John 3", "For God so loued the world")
        val plan = WidgetPlan("test", "Test plan", "Day 2", listOf(WidgetReading("Genesis 1", VerseRef("GEN", 1, 1), true)),
            finishedReadings = 4, totalReadings = 5, lastRead = clock - 3_600_000L)
        val snapshot = WidgetSnapshot("Geneva Bible, 1599", Theme.paper, place, plan = plan)
        assertEquals("Read today", WidgetContent(snapshot, clock, zone, words, scheme).label)
        assertEquals("Reading", WidgetContent(snapshot, clock + 86_400_000L, zone, words, scheme).label)
        assertEquals("John 3", WidgetContent(snapshot, clock, zone, words, scheme).title)
    }

    @Test fun anExcerptIsCutAtAWord() {
        assertEquals("one two", WidgetSnapshot.excerpt("one two", 10))
        assertEquals("one two…", WidgetSnapshot.excerpt("one two three", 10))
    }

    @Test fun linksReadBackAndOthersAreRefused() {
        for (link in listOf(AppLink.Read(VerseRef("PSA", 23, 1)), AppLink.Listen(null), AppLink.Listen(VerseRef("JHN", 3, 16)),
            AppLink.Plan("mcheyne"), AppLink.Today)) {
            assertEquals(link, AppLink.parse(link.url(scheme), scheme))
        }
        assertEquals("com.manugames.geneva://read?ref=PSA.23.1", AppLink.Read(VerseRef("PSA", 23, 1)).url(scheme))
        assertEquals(AppLink.Read(VerseRef("PSA", 23, 1)), AppLink.parse("COM.MANUGAMES.GENEVA://READ?ref=psa.23.1", scheme))
        assertNull(AppLink.parse("com.manugames.martin://read?ref=PSA.23.1", scheme))
        assertNull(AppLink.parse("com.manugames.geneva://read?ref=PSA.0.1", scheme))
        assertNull(AppLink.parse("com.manugames.geneva://read", scheme))
        assertNull(AppLink.parse("com.manugames.geneva://listen?ref=nonsense", scheme))
        assertNull(AppLink.parse("com.manugames.geneva://plan?id=", scheme))
        assertNull(AppLink.parse("com.manugames.geneva://delete", scheme))
        assertNull(AppLink.parse("https://manugames.com/geneva/", scheme))
    }

    @Test fun aJumpAwayFromTheSpokenVerseStopsThePageFollowingTheVoice() {
        val m = model()
        m.listening.attach(ListeningQueueTests.FakePlayer())
        m.listening.start(VerseRef("PSA", 23, 1))
        assertTrue(m.listening.following)
        m.go(VerseRef("PSA", 23, 1)) // the verse being read: still following
        assertTrue(m.listening.following)
        m.go(VerseRef("JHN", 3, 16))
        assertTrue(!m.listening.following)
        m.listening.returnToReading()
        assertTrue(m.listening.following)
    }

    @Test fun todaysReadingIsTheNextReadingOfAPlanBeingRead() {
        val m = model()
        assertNull(m.todaysReading)
        val plan = m.readingPlan("test")!!
        m.startPlan(plan)
        assertEquals(VerseRef("REV", 9, 1), m.todaysReading?.second)
        m.pausePlan(plan)
        assertNull(m.todaysReading)
    }
}
