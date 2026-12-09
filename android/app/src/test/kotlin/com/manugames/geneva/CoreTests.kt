package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.AudioPlaying
import com.manugames.geneva.core.BibleSearch
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.HighlightColor
import com.manugames.geneva.core.ListeningModel
import com.manugames.geneva.core.NoteOrder
import com.manugames.geneva.core.ReferenceParser
import com.manugames.geneva.core.SaveFiles
import com.manugames.geneva.core.SleepTimer
import com.manugames.geneva.core.TimingStore
import com.manugames.geneva.core.TrackID
import com.manugames.geneva.core.VerseRef
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** These run against the real bundled data (../Geneva/Resources), the same files the app ships. */
class CoreTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val store = BibleStore(DataSource.directory(resources))
    private val timing = TimingStore.of(store) { File(resources, it).isFile }

    private class FakePlayer : AudioPlaying {
        var loaded: String? = null
        var playing = false
        var ms = 0
        var speed = 1f
        var missing = setOf<String>()
        override fun load(file: String, title: String): Boolean {
            if (file in missing) return false
            loaded = file
            ms = 0
            playing = false
            return true
        }
        override fun play(): Boolean { playing = true; return true }
        override fun pause() { playing = false }
        override fun seek(toMs: Int) { ms = toMs }
        override fun setRate(rate: Float) { speed = rate }
        override val currentMs: Int get() = ms
        override var onTrackFinished: (() -> Unit)? = null
    }

    // The text

    @Test fun theWholeBibleIsThere() {
        assertEquals(66, store.books.size)
        assertEquals(1189, store.books.sumOf { it.chapterCount })
        assertEquals(31090, store.books.sumOf { store.text(it.id)!!.chapters.sumOf { c -> c.verses.size } })
        assertEquals(39, store.oldTestament.size)
        assertEquals(27, store.newTestament.size)
    }

    @Test fun noMarginalNotesFileIsEverRead() {
        // The store build must not carry the Geneva notes (legal ledger item 171). The Gradle
        // task takes only bible-*.json and timing-*.json; this guards the patterns.
        val build = File("build.gradle.kts").readText()
        assertTrue(build.contains("include(\"bible-index.json\", \"bible-*.json\", \"timing-*.json\", \"reading-plans.json\", \"glossary.json\")"))
        assertFalse(Regex("""include\([^)]*notes""").containsMatchIn(build))
    }

    @Test fun modernLettersSwapOnlySingleLetters() {
        val verse = store.verse(VerseRef("GEN", 1, 1))!!
        assertEquals("In the beginning God created the heauen and the earth.", verse.original)
        assertEquals("In the beginning God created the heaven and the earth.", verse.text(modernLetters = true))
        assertEquals(verse.original.length, verse.text(true).length)
    }

    @Test fun chaptersWalkAcrossBooks() {
        assertEquals(ChapterRef("EXO", 1), store.nextChapter(ChapterRef("GEN", 50)))
        assertEquals(ChapterRef("GEN", 50), store.previousChapter(ChapterRef("EXO", 1)))
        assertNull(store.previousChapter(ChapterRef("GEN", 1)))
        assertNull(store.nextChapter(ChapterRef("REV", 22)))
        assertEquals(VerseRef("REV", 22, 21), store.lastVerse(ChapterRef("REV", 22)))
        assertEquals(VerseRef("GEN", 1, 1), store.resolve(VerseRef("XXX", 9, 9)))
        assertEquals(VerseRef("GEN", 50, 1), store.resolve(VerseRef("GEN", 99, 3)))
        assertEquals(VerseRef("PSA", 23, 6), store.resolve(VerseRef("PSA", 23, 40)))
        assertEquals("Psalm 23:1", store.format(VerseRef("PSA", 23, 1)))
        assertEquals("Genesis 1", store.format(ChapterRef("GEN", 1)))
    }

    // References

    @Test fun referencesParse() {
        val parser = ReferenceParser(store)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("jn 3:16")!!.target)
        assertEquals(ChapterRef("1CO", 13), parser.parse("1 cor 13")!!.chapter)
        assertEquals(ChapterRef("PSA", 23), parser.parse("ps 23")!!.chapter)
        assertEquals(VerseRef("REV", 22, 21), parser.parse("rev 22 21")!!.target)
        assertEquals(VerseRef("1JN", 4, 8), parser.parse("1jn 4.8")!!.target)
        assertEquals(ChapterRef("GEN", 1), parser.parse("gen")!!.chapter)
        assertEquals(VerseRef("JUD", 1, 5), parser.parse("jude 5")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("john 3:16-18")!!.target)
        assertEquals(VerseRef("1SA", 3, 10), parser.parse("first samuel 3:10")!!.target)
        assertNull(parser.parse("love"))
        assertNull(parser.parse("jo 3"))
        assertNull(parser.parse("john 99"))
        assertNull(parser.parse("john 3:999"))
        assertNull(parser.parse("is"))
    }

    // Search

    @Test fun searchFoldsOldLetters() = runBlocking {
        val search = BibleSearch(store)
        val results = search.search("love one another")
        assertEquals(13, results.totalCount)
        val first = results.hits.first()
        assertEquals(VerseRef("JHN", 13, 34), first.ref)
        for (range in first.ranges) assertEquals("love one another", first.text.substring(range.first, range.last + 1).lowercase())
        // The 1599 text spells it "loue"; the search finds it either way and in either spelling.
        val old = search.search("love one another", modernLetters = false)
        assertEquals(13, old.totalCount)
        assertTrue(old.hits.first().text.contains("loue one another"))
        assertEquals(0, search.search("lov").totalCount)
        assertTrue(search.search("lov*").totalCount > 300)
        assertEquals(0, search.search("   ").totalCount)
        assertTrue(search.search("jesus", limit = 10).isTruncated)
    }

    // The voice

    @Test fun everyVerseHasItsWordsTimed() {
        assertEquals(66, timing.booksWithTiming.size)
        for (book in store.books) {
            val text = store.text(book.id)!!
            for (chapter in text.chapters) for (verse in chapter.verses) {
                val t = timing.timing(VerseRef(book.id, chapter.n, verse.n))
                assertNotNull("${book.id} ${chapter.n}:${verse.n}", t)
                assertEquals("${book.id} ${chapter.n}:${verse.n}", verse.original.split(' ').size, t!!.wordCount)
            }
        }
    }

    @Test fun theSpokenPositionNeverBlinksOff() {
        val id = timing.locate(VerseRef("GEN", 1, 2))!!.track
        val track = timing.track(id)!!
        // Before the first word of the first verse (the spoken heading): that verse, no word.
        val heading = timing.position(id, 0)!!
        assertEquals(VerseRef("GEN", 1, 1), heading.verse)
        assertNull(heading.word)
        // In the silence that leads into verse 2 the mark stays on verse 1's last word.
        val second = track.verses[1]
        val leadIn = timing.position(id, second.startMs)!!
        if (second.startMs < second.wordStartMs(0)) {
            assertEquals(VerseRef("GEN", 1, 1), leadIn.verse)
            assertEquals(track.verses[0].wordCount - 1, leadIn.word)
        }
        val spoken = timing.position(id, second.wordStartMs(0))!!
        assertEquals(VerseRef("GEN", 1, 2), spoken.verse)
        assertEquals(0, spoken.word)
        assertEquals(VerseRef("EXO", 1, 1), timing.verseAfter(VerseRef("GEN", 50, 26)))
        assertEquals(VerseRef("GEN", 50, 26), timing.verseBefore(VerseRef("EXO", 1, 1)))
        assertNull(timing.verseAfter(VerseRef("REV", 22, 21)))
        assertEquals(TrackID("GEN", 0), timing.firstTrack)
        assertEquals(VerseRef("GEN", 2, 1), timing.nextChapterStart(VerseRef("GEN", 1, 5)))
        assertEquals(VerseRef("GEN", 1, 1), timing.previousChapterStart(VerseRef("GEN", 2, 3)))
    }

    private fun listening(player: FakePlayer, clock: () -> Long = { 0L }): ListeningModel =
        ListeningModel(store, timing, now = clock).also { it.attach(player) }

    @Test fun listenFromHereStartsAtTheVerse() {
        val player = FakePlayer()
        val model = listening(player)
        assertTrue(model.start(VerseRef("JHN", 1, 3)))
        assertEquals("JHN-001", player.loaded)
        assertTrue(player.playing)
        assertTrue(model.isActive && model.isPlaying && model.following)
        assertEquals(VerseRef("JHN", 1, 3), model.currentVerse)
        assertNull(model.currentWord)
        assertEquals(timing.locate(VerseRef("JHN", 1, 3))!!.startMs, player.ms)
        // The first verse of a track starts at 0, so the heading is heard.
        model.start(VerseRef("JHN", 1, 1))
        assertEquals(0, player.ms)
        // From a word: seeks to that word.
        model.start(VerseRef("JHN", 1, 3), word = 4)
        assertEquals(timing.wordStartMs(VerseRef("JHN", 1, 3), 4), player.ms)
        assertEquals(4, model.currentWord)
    }

    @Test fun theMarkFollowsTheAudioAndTracksAdvance() {
        val player = FakePlayer()
        val model = listening(player)
        model.start(VerseRef("GEN", 1, 1))
        val v3 = timing.timing(VerseRef("GEN", 1, 3))!!
        player.ms = v3.wordStartMs(2) + 1
        model.tick()
        assertEquals(VerseRef("GEN", 1, 3), model.currentVerse)
        assertEquals(2, model.currentWord)
        // Pause keeps the word; play carries on.
        model.pause()
        assertFalse(player.playing)
        assertEquals(2, model.currentWord)
        assertTrue(model.resume())
        // The end of the track moves to the next chapter and keeps playing.
        player.ms = timing.track(TrackID("GEN", 0))!!.durationMs
        model.tick()
        assertEquals("GEN-002", player.loaded)
        assertEquals(VerseRef("GEN", 2, 1), model.currentVerse)
        assertTrue(player.playing)
        // Across a book.
        model.start(VerseRef("GEN", 50, 26))
        player.onTrackFinished!!.invoke()
        assertEquals("EXO-001", player.loaded)
        assertEquals(VerseRef("EXO", 1, 1), model.currentVerse)
    }

    @Test fun theEndOfTheBiblePausesOnTheLastWord() {
        val player = FakePlayer()
        val model = listening(player)
        val last = VerseRef("REV", 22, 21)
        model.start(last)
        player.onTrackFinished!!.invoke()
        assertFalse(model.isPlaying)
        assertTrue(model.isActive)
        assertEquals(last, model.currentVerse)
        assertEquals(timing.timing(last)!!.wordCount - 1, model.currentWord)
        // Play says the last verse again.
        assertTrue(model.resume())
        assertEquals(timing.locate(last)!!.startMs, player.ms)
    }

    @Test fun skipsAndChapters() {
        val player = FakePlayer()
        val model = listening(player)
        model.start(VerseRef("GEN", 1, 31))
        model.skipVerse(1)
        assertEquals(VerseRef("GEN", 2, 1), model.currentVerse)
        assertEquals("GEN-002", player.loaded)
        model.skipVerse(-1)
        assertEquals(VerseRef("GEN", 1, 31), model.currentVerse)
        model.nextChapter()
        assertEquals(VerseRef("GEN", 2, 1), model.currentVerse)
        // Within three seconds of a chapter's start, previous goes to the chapter before.
        model.previousChapter()
        assertEquals(VerseRef("GEN", 1, 1), model.currentVerse)
        model.pause()
        model.skipVerse(1)
        assertFalse("a skip while paused stays paused", player.playing)
    }

    @Test fun sleepTimerAndRate() {
        var clock = 0L
        val player = FakePlayer()
        val model = listening(player) { clock }
        model.start(VerseRef("PSA", 23, 1))
        model.chooseSleepTimer(15)
        assertEquals(15, model.activeSleepMinutes)
        clock = 15 * 60_000L
        model.tick()
        assertFalse(model.isPlaying)
        assertEquals(SleepTimer.Off, model.sleepTimer)
        model.resume()
        model.chooseSleepTimer(SleepTimer.EndOfChapter)
        player.onTrackFinished!!.invoke()
        assertFalse("end of chapter pauses at the next chapter's start", model.isPlaying)
        assertEquals(VerseRef("PSA", 24, 1), model.currentVerse)
        model.chooseRate(1.4f)
        assertEquals(1.5f, model.rate)
        assertEquals(1.5f, player.speed)
        assertEquals("1.5×", ListeningModel.rateText(1.5f))
        assertEquals("1×", ListeningModel.rateText(1f))
        assertEquals("0.75×", ListeningModel.rateText(0.75f))
    }

    @Test fun aMissingRecordingIsSaidPlainly() {
        val player = FakePlayer().apply { missing = setOf("JHN-001") }
        val model = listening(player)
        assertFalse(model.start(VerseRef("JHN", 1, 1)))
        assertFalse(model.isActive)
        assertNotNull(model.problem)
        model.audioFileAvailable = { it != "ROM-008" }
        assertFalse(model.canListen(VerseRef("ROM", 8, 28)))
        assertTrue(model.canListen(VerseRef("ROM", 9, 1)))
    }

    @Test fun stoppingKeepsThePlaceAndFollowingStopsOnAHandTurn() {
        val player = FakePlayer()
        val model = listening(player)
        model.start(VerseRef("ROM", 8, 28))
        val token = model.followToken
        model.stopFollowing()
        assertFalse(model.following)
        model.returnToReading()
        assertTrue(model.following)
        assertEquals(token + 1, model.followToken)
        player.ms += 1500
        model.stop()
        assertFalse(model.isActive)
        assertNull(model.currentVerse)
        assertEquals(VerseRef("ROM", 8, 28), model.resumePoint!!.verse)
        // Play with no session reopens there.
        assertTrue(model.resume())
        assertEquals(VerseRef("ROM", 8, 28), model.currentVerse)
    }

    // Saved items

    @Test fun savedItemsSurviveARestart() {
        val dir = Files.createTempDirectory("geneva-save").toFile()
        var clock = 1_000L
        val first = AppModel(store, timing, SaveFiles(dir), now = { clock })
        val verse = VerseRef("ROM", 8, 28)
        first.go(verse)
        first.highlight(verse, HighlightColor.yellow)
        first.toggleBookmark(verse)
        first.setNote("All things.", verse)
        clock = 2_000L
        first.setNote("Second note", VerseRef("GEN", 1, 1))
        first.updateSettings { it.copy(modernLetters = false).withFontSize(99f) }
        first.go(ChapterRef("PSA", 23))

        val second = AppModel(store, timing, SaveFiles(dir))
        assertEquals(VerseRef("PSA", 23, 1), second.position)
        assertTrue(second.canGoBack)
        assertEquals(HighlightColor.yellow, second.highlightColor(verse))
        assertTrue(second.isBookmarked(verse))
        assertEquals("All things.", second.note(verse)!!.text)
        assertEquals(34f, second.settings.fontSize)
        assertFalse(second.settings.modernLetters)
        assertEquals(setOf(28), second.notedVerses(verse.chapterRef))
        assertEquals(listOf(VerseRef("GEN", 1, 1), verse), second.library.notes(NoteOrder.bibleOrder).map { it.ref })
        assertEquals(verse, second.library.notes(NoteOrder.newestFirst).last().ref)
        assertEquals(1, second.library.searchNotes("THINGS", NoteOrder.bibleOrder).size)
        assertTrue(second.citation(verse).endsWith("Romans 8:28 (Geneva Bible, 1599)"))
        assertTrue(second.myNotesExport().startsWith("My notes, Geneva Bible, 1599\n\nGenesis 1:1\n"))
        second.goBack()
        assertEquals(verse, second.position)
        second.setNote("   ", verse)
        assertNull(second.note(verse))
        dir.deleteRecursively()
    }
}
