package com.manugames.geneva

import com.manugames.geneva.audio.CarLibrary
import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The lists Android Auto shows (the Android side of CarPlayLibrary), on the real data. */
class CarLibraryTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val store = BibleStore(DataSource.directory(resources))
    private val player = ListeningQueueTests.FakePlayer()
    private val words = CarLibrary.Words("Old Testament", "New Testament", "Resume", "This book has no recording.", "Playing")

    private fun library(recorded: (String) -> Boolean = { true }): Pair<AppModel, CarLibrary> {
        val timing = TimingStore.of(store) { recorded(it.removePrefix("timing-").removeSuffix(".json")) && File(resources, it).isFile }
        val model = AppModel(store, timing, SaveFiles(null))
        model.listening.attach(player)
        return model to CarLibrary(model, words)
    }

    @Test fun theRootIsTheTwoTestamentsAsTabs() {
        val (_, car) = library()
        val root = car.children(CarLibrary.ROOT)!!
        assertEquals(listOf("Old Testament", "New Testament"), root.map { it.title })
        assertTrue(root.all { it.browsable && !it.playable })
        assertEquals(store.edition, car.root.title)
    }

    @Test fun eachTestamentListsItsBooksAndResumeComesFirstOnceThereIsAPlace() {
        val (model, car) = library()
        val old = car.children(CarLibrary.OLD)!!
        assertEquals(39, old.size)
        assertEquals("Genesis", old.first().title)
        assertEquals(27, car.children(CarLibrary.NEW)!!.size)
        assertTrue(car.children(CarLibrary.RECENT)!!.isEmpty())

        model.listening.start(VerseRef("PSA", 23, 1))
        val resume = car.children(CarLibrary.NEW)!!.first()
        assertEquals("Resume", resume.title)
        assertEquals("Psalm 23", resume.subtitle)
        assertTrue(resume.playable)
        // The book being heard says so.
        assertEquals("Playing", car.children(CarLibrary.OLD)!!.first { it.title == "Psalms" }.subtitle)

        model.listening.stop()
        assertEquals("Psalm 23:1", car.children(CarLibrary.RECENT)!!.single().subtitle)
    }

    @Test fun aBookListsItsChaptersAndALongOneComesInRuns() {
        val (_, car) = library()
        val genesis = car.children("${CarLibrary.BOOK}GEN")!!
        assertEquals(50, genesis.size)
        assertEquals("Genesis 1", genesis.first().title)
        assertTrue(genesis.all { it.playable && !it.browsable })

        val psalms = car.children("${CarLibrary.BOOK}PSA")!!
        assertEquals(listOf("Psalm 1–100", "Psalm 101–150"), psalms.map { it.title })
        assertTrue(psalms.all { it.browsable })
        val second = car.children(psalms[1].id)!!
        assertEquals(50, second.size)
        assertEquals("Psalm 101", second.first().title)
        assertNull(car.children("${CarLibrary.RUN}PSA/140-160"))
    }

    @Test fun aBookWithNoRecordingSaysSoAndCannotBeOpened() {
        val (_, car) = library { it != "MAT" }
        val matthew = car.children(CarLibrary.NEW)!!.first { it.title == "Matthew" }
        assertEquals("This book has no recording.", matthew.subtitle)
        assertFalse(matthew.browsable)
        assertTrue(car.children(matthew.id)!!.isEmpty())
    }

    @Test fun choosingAChapterPlaysItFromItsFirstVerse() {
        val (model, car) = library()
        assertTrue(car.play(CarLibrary.chapterID(ChapterRef("JHN", 3))))
        assertEquals(VerseRef("JHN", 3, 1), model.listening.currentVerse)
        assertTrue(model.listening.isPlaying)
        val john3 = car.children("${CarLibrary.BOOK}JHN")!!.first { it.title == "John 3" }
        assertEquals("Playing", john3.subtitle)
        assertEquals(listOf(CarLibrary.RECENT, CarLibrary.OLD, CarLibrary.NEW, "${CarLibrary.BOOK}JHN"),
            car.parentsShowing(ChapterRef("JHN", 3)))
        assertTrue("run/PSA/101-150" in car.parentsShowing(ChapterRef("PSA", 119)))
        assertFalse(car.play("chapter/XYZ/1"))
        assertFalse(car.play("nonsense"))
    }

    @Test fun resumeGoesOnWhereListeningStoppedOrFromThePlaceBeingRead() {
        val (model, car) = library()
        model.go(VerseRef("ROM", 8, 28))
        // Never having listened: from the place being read.
        assertTrue(car.play(CarLibrary.RESUME))
        assertEquals(VerseRef("ROM", 8, 28), model.listening.currentVerse)
        model.listening.start(VerseRef("PSA", 23, 3))
        model.listening.stop()
        assertTrue(car.play(CarLibrary.RESUME))
        assertEquals(VerseRef("PSA", 23, 3), model.listening.currentVerse)
        assertEquals("Psalm 23", car.item(CarLibrary.RESUME)?.subtitle)
    }
}
