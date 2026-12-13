package com.manugames.geneva

import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.ReadAlong
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.VerseRef
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The TV read-along's rules (core/ReadAlong.kt), and that its word marks line up with the text in every edition. */
class ReadAlongTests {
    @Test fun theScreenShowsTheChapterBeingHeardElseThePlace() {
        val place = VerseRef("JHN", 3, 16)
        assertEquals(ChapterRef("JHN", 3), ReadAlong.shownChapter(null, place))
        assertEquals(ChapterRef("PSA", 23), ReadAlong.shownChapter(VerseRef("PSA", 23, 4), place))
    }

    @Test fun playTogglesResumesOrStartsTheChapter() {
        val psalm = ChapterRef("PSA", 23)
        assertEquals(ReadAlong.PlayAction.Toggle, ReadAlong.playAction(true, null, psalm))
        assertEquals(ReadAlong.PlayAction.Resume, ReadAlong.playAction(false, VerseRef("PSA", 23, 3), psalm))
        assertEquals(ReadAlong.PlayAction.Start(VerseRef("PSA", 23, 1)), ReadAlong.playAction(false, VerseRef("JHN", 1, 1), psalm))
        assertEquals(ReadAlong.PlayAction.Start(VerseRef("PSA", 23, 1)), ReadAlong.playAction(false, null, psalm))
    }

    @Test fun wordsAreCountedAsTheTimingsCountThem() {
        val text = "In the beginning God created"
        assertEquals(0 until 2, ReadAlong.wordRange(text, 0))
        assertEquals(7 until 16, ReadAlong.wordRange(text, 2))
        assertEquals(21 until 28, ReadAlong.wordRange(text, 4))
        assertNull(ReadAlong.wordRange(text, 5))
        assertNull(ReadAlong.wordRange(text, -1))
        // Punctuation stays with its word: the mark covers "light:".
        assertEquals(13 until 19, ReadAlong.wordRange("Let there be light: and", 3))
    }

    @Test fun theSpokenLineSitsAThirdDown() {
        assertEquals(0, ReadAlong.scrollTarget(100, 900, 5000))
        assertEquals(700, ReadAlong.scrollTarget(1000, 900, 5000))
        assertEquals(400, ReadAlong.scrollTarget(4000, 900, 400))
        assertEquals(0, ReadAlong.scrollTarget(4000, 900, -10))
    }

    /** Every word the narration names exists in the text the screen shows, in all four editions. */
    @Test fun everyTimedWordIsAWordOnTheScreen() {
        val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
        val editions = File(System.getProperty("geneva.editions") ?: error("geneva.editions is not set"))
        val folders = listOf(resources) + listOf("reinavalera", "diodati", "martin").map { File(editions, "$it/Bundle") }
        var checked = 0
        for (folder in folders) {
            if (!File(folder, "bible-index.json").isFile) continue
            val store = BibleStore(DataSource.directory(folder))
            val timing = TimingStore.of(store) { File(folder, it).isFile }
            for (chapter in listOf(ChapterRef("GEN", 1), ChapterRef("PSA", 23), ChapterRef("JHN", 1), ChapterRef("REV", 22))) {
                val verses = store.chapter(chapter)?.verses ?: error("$folder: no $chapter")
                for (verse in verses) {
                    val ref = VerseRef(chapter.book, chapter.chapter, verse.n)
                    val location = timing.locate(ref) ?: continue
                    val spoken = timing.track(location.track)?.verses?.getOrNull(location.verseIndex) ?: continue
                    val text = verse.text(true)
                    for (w in 0 until spoken.wordCount) {
                        assertTrue("${folder.name} $ref word $w of ${spoken.wordCount}: not in ${text.take(60)}", ReadAlong.wordRange(text, w) != null)
                    }
                    checked++
                }
            }
        }
        assertTrue("checked $checked verses", checked > 100)
    }
}
