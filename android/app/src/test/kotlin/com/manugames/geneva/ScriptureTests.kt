package com.manugames.geneva

import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.ScriptureList
import com.manugames.geneva.core.ScriptureOrder
import com.manugames.geneva.core.ScriptureRandom
import com.manugames.geneva.core.ScriptureSchedule
import com.manugames.geneva.core.ScriptureSettings
import com.manugames.geneva.core.ScriptureCadence
import com.manugames.geneva.core.VerseSpan
import java.io.File
import java.time.DayOfWeek.MONDAY
import java.time.DayOfWeek.SUNDAY
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Scripture notifications: the list, the times, the order without repeats, and "any verse that reads on its own". */
class ScriptureTests {
    private val utc = ZoneOffset.UTC
    private val newYork = ZoneId.of("America/New_York")
    private fun at(zone: ZoneId, y: Int, m: Int, d: Int, h: Int, min: Int = 0): Long =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toInstant().toEpochMilli()

    private val editions = File(System.getProperty("geneva.editions") ?: error("geneva.editions is not set"))
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val listFile = File(editions, ScriptureList.FILE_NAME)
    private val stores: Map<String, BibleStore> by lazy {
        (mapOf("geneva" to resources) + listOf("reinavalera", "diodati", "martin").associateWith { File(editions, "$it/Bundle") })
            .mapValues { BibleStore(DataSource.directory(it.value)) }
    }

    @Test fun referencesParse() {
        assertEquals(VerseSpan("JHN", 3, 16), VerseSpan.parse("JHN.3.16"))
        assertEquals(VerseSpan("PSA", 91, 1, 2), VerseSpan.parse("PSA.91.1-2"))
        assertNull(VerseSpan.parse("PSA.91.1-9"))
        assertNull(VerseSpan.parse("PSA.91.2-1"))
        assertNull(VerseSpan.parse("John 3:16"))
        assertEquals("NUM.6.24-26", VerseSpan.parse("NUM.6.24-26")!!.id)
    }

    @Test fun theHeadingRuleCatchesTitlesAndAcrosticLetters() {
        for (t in listOf("A Psalme of David. The Lord is my shepheard", "BETH. Wherewith shall a yong man", "He. Vau. Fai-moi marcher", "Psaume de David. L’Eternel"))
            assertTrue(t, ScriptureRandom.opensWithHeading(t))
        for (t in listOf("The Lord is my shepheard, I shall not want.", "Hear my prayer, O Lord.", "Pero tú, Señor"))
            assertFalse(t, ScriptureRandom.opensWithHeading(t))
    }

    /** Any verse: a heading inside the verse is judged on each edition's own text, as on iOS. */
    @Test fun anyVerseSkipsATitleOrLetterInsideTheVerse() {
        fun alone(edition: String, ref: String): Boolean {
            val store = stores.getValue(edition)
            val span = VerseSpan.parse(ref)!!
            return ScriptureRandom.standsAlone(store.verse(span.start)!!.original, store.language ?: "en")
        }
        assertFalse(alone("geneva", "PSA.23.1"))
        assertFalse(alone("martin", "PSA.23.1"))
        assertFalse(alone("geneva", "PSA.119.9"))
        assertTrue(alone("reinavalera", "PSA.23.1"))
        assertTrue(alone("diodati", "PSA.23.1"))
        assertTrue(alone("reinavalera", "PSA.106.1"))
    }

    /** Every listed reference exists, means the same words in all four editions, and opens with no heading. */
    @Test fun theListHoldsInEveryEdition() {
        val list = ScriptureList.decode(listFile.readText())
        assertTrue("the list has ${list.size} verses", list.size >= 100)
        assertEquals("no verse twice", list.size, list.map { it.id }.toSet().size)
        for (span in list) {
            val counts = stores.mapValues { (_, store) -> store.book(span.book)?.verseCounts?.getOrNull(span.chapter - 1) }
            assertEquals("${span.id}: the chapter has the same verses everywhere: $counts", 1, counts.values.toSet().size)
            val count = counts.values.first() ?: error("${span.id}: no such chapter")
            assertTrue("${span.id}: past the chapter's end", span.last <= count)
            for ((edition, store) in stores) {
                for (v in span.verses) {
                    val text = store.verse(com.manugames.geneva.core.VerseRef(span.book, span.chapter, v))?.original
                    assertTrue("$edition ${span.id}: verse $v is missing", !text.isNullOrBlank())
                    assertFalse("$edition ${span.id}: verse $v opens with a heading: ${text?.take(60)}", ScriptureRandom.opensWithHeading(text!!))
                }
            }
        }
    }

    @Test fun atATimeOnChosenDays() {
        val daily = ScriptureSettings(minutes = 8 * 60)
        assertEquals(at(utc, 2027, 3, 1, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 7), daily, utc))
        assertEquals(at(utc, 2027, 3, 2, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 8), daily, utc))
        // 1 March 2027 is a Monday; chosen days, Sundays only: the 7th.
        val sundays = daily.copy(cadence = ScriptureCadence.weekdays, days = setOf(SUNDAY))
        assertEquals(at(utc, 2027, 3, 7, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 7), sundays, utc))
        // The chosen days are kept but not used while every day is chosen, as on iOS.
        assertEquals(at(utc, 2027, 3, 1, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 7), sundays.copy(cadence = ScriptureCadence.daily), utc))
    }

    @Test fun everyFewHoursInsideTheWindow() {
        val s = ScriptureSettings(cadence = ScriptureCadence.interval, interval = 3 * 60, from = 8 * 60, until = 21 * 60)
        assertEquals(listOf(8, 11, 14, 17, 20).map { it * 60 }, ScriptureSchedule.slots(s))
        assertEquals(at(utc, 2027, 3, 1, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 2), s, utc))
        assertEquals(at(utc, 2027, 3, 1, 14), ScriptureSchedule.next(at(utc, 2027, 3, 1, 11), s, utc))
        // After the last of the day: the first of the next day. Through the day is every day, as on iOS,
        // whatever days were chosen for Chosen days.
        assertEquals(at(utc, 2027, 3, 2, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 20, 30), s, utc))
        assertEquals(at(utc, 2027, 3, 2, 8), ScriptureSchedule.next(at(utc, 2027, 3, 1, 20, 30), s.copy(days = setOf(MONDAY)), utc))
        // Half an hour is the shortest gap.
        assertEquals(27, ScriptureSchedule.slots(s.copy(interval = 30)).size)
        assertEquals(30, ScriptureSchedule.slots(s.copy(interval = 5))[1] - ScriptureSchedule.slots(s.copy(interval = 5))[0])
    }

    @Test fun summerTimeKeepsTheClock() {
        val s = ScriptureSettings(minutes = 7 * 60)
        assertEquals(at(newYork, 2027, 3, 14, 7), ScriptureSchedule.next(at(newYork, 2027, 3, 13, 8), s, newYork))
    }

    @Test fun aLateAlarmIsNotShown() {
        val s = ScriptureSettings(cadence = ScriptureCadence.interval, interval = 2 * 60, from = 8 * 60, until = 20 * 60)
        assertTrue(ScriptureSchedule.due(at(utc, 2027, 3, 1, 10, 5), s, utc))
        assertFalse(ScriptureSchedule.due(at(utc, 2027, 3, 1, 7, 55), s, utc))
        assertTrue(ScriptureSchedule.due(at(utc, 2027, 3, 1, 20, 30), s, utc))
        assertFalse(ScriptureSchedule.due(at(utc, 2027, 3, 1, 22), s, utc))
        // A Monday alarm when chosen days are Sundays only.
        assertFalse(ScriptureSchedule.due(at(utc, 2027, 3, 1, 8, 5), ScriptureSettings(cadence = ScriptureCadence.weekdays, days = setOf(SUNDAY)), utc))
    }

    @Test fun eachVerseOnceBeforeAnyComesAgain() {
        val size = 7
        var order = ScriptureOrder(seed = 42)
        val rounds = mutableListOf<List<Int>>()
        repeat(5) {
            val round = mutableListOf<Int>()
            repeat(size) {
                val (index, next) = order.take(size)
                round += index
                order = next
            }
            rounds += round
        }
        for (round in rounds) assertEquals((0 until size).toSet(), round.toSet())
        for (i in 1 until rounds.size) assertTrue("a round never opens with the verse that closed the last", rounds[i].first() != rounds[i - 1].last())
        // The order survives being saved: the same seed and position give the same next verse.
        assertEquals(ScriptureOrder(9, 3).take(size), ScriptureOrder(9, 3).take(size))
    }

    @Test fun anyVerseReadsOnItsOwn() {
        assertTrue(ScriptureRandom.standsAlone("The Lord is my shepheard, I shall not want.", "en"))
        assertFalse(ScriptureRandom.standsAlone("And God said, Let there be light: And there was light.", "en"))
        assertFalse(ScriptureRandom.standsAlone("A Psalme of David. The Lord is my shepheard, I shall not want.", "en"))
        assertFalse(ScriptureRandom.standsAlone("Jesus wept.", "en"))
        assertFalse(ScriptureRandom.standsAlone("To goe into the holes of the rockes, and into the toppes of the ragged rockes.", "en"))
        assertFalse(ScriptureRandom.standsAlone("who was the sonne of Enos, the sonne of Seth, the sonne of Adam,", "en"))
        assertFalse(ScriptureRandom.standsAlone("Car Dieu a tant aimé le monde, qu’il a donné son Fils unique.", "fr"))
        for ((edition, store) in stores) {
            val language = store.language ?: "en"
            val random = Random(edition.hashCode())
            repeat(20) {
                val span = ScriptureRandom.pick(store.books, { store.verse(it)?.original }, language, emptySet(), random)
                assertNotNull("$edition: no verse found", span)
                val text = store.verse(span!!.start)!!.original
                assertTrue("$edition ${span.id}: $text", ScriptureRandom.standsAlone(text, language))
            }
        }
    }

    @Test fun anyVerseSkipsTheRecentOnes() {
        val store = stores.getValue("geneva")
        val seen = mutableSetOf<String>()
        val random = Random(7)
        repeat(50) {
            val span = ScriptureRandom.pick(store.books, { store.verse(it)?.original }, "en", seen, random)!!
            assertFalse(span.id in seen)
            seen += span.id
        }
    }
}
