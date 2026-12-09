package com.manugames.geneva

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BibleSearch
import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.ChapterRef
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.ReferenceParser
import com.manugames.geneva.core.VerseRef
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

/**
 * The first sibling edition (docs/SIBLINGS.md): the Reina-Valera 1865 data built by
 * tools/edition_text.py. These check what an edition's data can change: names, the abbreviations
 * typed in search, the word for one psalm, psalm titles, and search that ignores accents. The
 * Swift twin is GenevaCore/Tests/GenevaCoreTests/SiblingEditionTests.swift.
 */
class SiblingEditionTests {
    private val folder = File(System.getProperty("geneva.editions") ?: "", "reinavalera/Bundle")
    private val store by lazy { BibleStore(DataSource.directory(folder)) }

    @Before fun theEditionIsBuilt() {
        assumeTrue("Editions/reinavalera/Bundle is not built", File(folder, "bible-index.json").isFile)
    }

    @Test fun theEditionDescribesItself() {
        assertEquals(66, store.books.size)
        assertEquals("Reina-Valera 1865", store.edition)
        assertEquals("es", store.language)
        assertTrue(store.foldsAccents)
        assertFalse(store.hasModernLetters)
        assertEquals(1189, store.books.sumOf { it.chapterCount })
        assertEquals(31_098, store.books.sumOf { it.verseCounts.sum() })
    }

    @Test fun namesAndReferencesAreTheEditionsOwn() {
        assertEquals("Génesis", store.book("GEN")!!.name)
        assertEquals("Salmo", store.book("PSA")!!.chapterTitleName)
        assertTrue(store.book("PSA")!!.hasChapterName)
        assertFalse(store.book("JHN")!!.hasChapterName)
        assertEquals("Salmo 23:1", store.format(VerseRef("PSA", 23, 1)))
        assertEquals("Juan 3", store.format(ChapterRef("JHN", 3)))
        assertEquals("1 Co 13:4", store.format(VerseRef("1CO", 13, 4), short = true))
    }

    @Test fun psalmTitlesAreChapterTitles() {
        assertEquals("Salmo de David.", store.chapter(ChapterRef("PSA", 23))!!.title)
        assertEquals("Jehová es mi pastor; no me faltará.", store.verse(VerseRef("PSA", 23, 1))!!.original)
        assertNull(store.chapter(ChapterRef("PSA", 1))!!.title)
        assertNull(store.chapter(ChapterRef("JHN", 3))!!.title)
    }

    @Test fun aVerseSlotTheSourceLeavesEmptyIsLeftOut() {
        assertEquals(VerseRef("1CH", 3, 23), store.lastVerse(ChapterRef("1CH", 3)))
        assertEquals(VerseRef("PSA", 13, 5), store.lastVerse(ChapterRef("PSA", 13)))
    }

    @Test fun spanishReferencesParse() {
        val parser = ReferenceParser(store)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("jn 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("juan 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("Juan 3.16")!!.target)
        assertEquals(VerseRef("PSA", 23, 1), parser.parse("sal 23")!!.target)
        assertEquals(VerseRef("PSA", 23, 4), parser.parse("salmo 23:4")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("1 co 13")!!.target)
        assertEquals(VerseRef("1CO", 13, 4), parser.parse("1co 13:4")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("primera corintios 13")!!.target)
        assertEquals(VerseRef("GEN", 1, 1), parser.parse("Génesis 1")!!.target)
        assertEquals(VerseRef("GEN", 1, 3), parser.parse("genesis 1:3")!!.target)
        assertEquals(VerseRef("EXO", 20, 1), parser.parse("éxodo 20")!!.target)
        assertEquals(VerseRef("JOS", 1, 1), parser.parse("josué 1")!!.target)
        assertEquals(VerseRef("REV", 22, 21), parser.parse("ap 22:21")!!.target)
        assertEquals(VerseRef("ACT", 2, 1), parser.parse("hch 2")!!.target)
        assertEquals(VerseRef("JAS", 1, 5), parser.parse("stg 1:5")!!.target)
        assertEquals(VerseRef("JDG", 5, 1), parser.parse("jue 5")!!.target)
        assertEquals(VerseRef("JUD", 1, 5), parser.parse("judas 5")!!.target)
    }

    @Test fun englishAbbreviationsAreNotTheEditions() {
        val parser = ReferenceParser(store)
        assertNull(parser.parse("rev 1"))
        assertNull(parser.parse("matthew 5"))
        assertNull(parser.parse("amor"))
        assertNull(parser.parse("jehová"))
    }

    @Test fun searchIgnoresAccents() = runBlocking {
        val search = BibleSearch(store)
        val plain = search.search("jehova es mi pastor")
        assertEquals(listOf(VerseRef("PSA", 23, 1)), plain.hits.map { it.ref })
        val range = plain.hits[0].ranges[0]
        assertEquals("Jehová es mi pastor", plain.hits[0].text.substring(range.first, range.last + 1))
        assertEquals(listOf(VerseRef("PSA", 23, 1)), search.search("Jehová es mi pastor").hits.map { it.ref })
        val senor = search.search("senor").totalCount
        assertEquals(senor, search.search("Señor").totalCount)
        assertTrue(senor > 1000)
    }

    @Test fun searchStartsWordsAfterSpanishMarksAndCrossesPunctuation() = runBlocking {
        val search = BibleSearch(store)
        // Psalm 119:9 opens "¿Con qué limpiará el mozo su camino? cuando guardare tu palabra."
        val hit = search.search("con que limpiara").hits.first { it.ref == VerseRef("PSA", 119, 9) }
        assertEquals("Con qué limpiará", hit.text.substring(hit.ranges[0].first, hit.ranges[0].last + 1))
        val across = search.search("su camino cuando guardare")
        assertEquals(listOf(VerseRef("PSA", 119, 9)), across.hits.map { it.ref })
        val r = across.hits[0].ranges[0]
        assertEquals("su camino? cuando guardare", across.hits[0].text.substring(r.first, r.last + 1))
    }

    @Test fun searchKeepsWholeWordsAndWordEndings() = runBlocking {
        val search = BibleSearch(store)
        for (hit in search.search("amo").hits.take(50)) {
            for (r in hit.ranges) assertTrue(hit.text.substring(r.first, r.last + 1).lowercase() in setOf("amo", "amó"))
        }
        val john = search.search("unigenit*").hits.first { it.ref == VerseRef("JHN", 3, 16) }
        assertEquals("unigénit", john.text.substring(john.ranges[0].first, john.ranges[0].last + 1))
        // v and u, j and i are different letters here, unlike in the 1599 English.
        for (hit in search.search("vino").hits.take(20)) {
            assertEquals("vino", hit.text.substring(hit.ranges[0].first, hit.ranges[0].last + 1).lowercase())
        }
    }
}
