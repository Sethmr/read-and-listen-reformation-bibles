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
 * The Italian sibling edition (docs/SIBLINGS.md): the Diodati data built by tools/edition_text.py.
 * The Swift twin is GenevaCore/Tests/GenevaCoreTests/DiodatiEditionTests.swift.
 */
class DiodatiEditionTests {
    private val folder = File(System.getProperty("geneva.editions") ?: "", "diodati/Bundle")
    private val store by lazy { BibleStore(DataSource.directory(folder)) }

    @Before fun theEditionIsBuilt() {
        assumeTrue("Editions/diodati/Bundle is not built", File(folder, "bible-index.json").isFile)
    }

    @Test fun theEditionDescribesItself() {
        assertEquals(66, store.books.size)
        assertEquals("Bibbia Diodati", store.edition)
        assertEquals("it", store.language)
        assertTrue(store.foldsAccents)
        assertFalse(store.hasModernLetters)
        assertEquals(1189, store.books.sumOf { it.chapterCount })
        assertEquals(31_095, store.books.sumOf { it.verseCounts.sum() })
    }

    @Test fun namesAndReferencesAreTheEditionsOwn() {
        assertEquals("Genesi", store.book("GEN")!!.name)
        assertEquals("Giosuè", store.book("JOS")!!.name)
        assertEquals("Salmo", store.book("PSA")!!.chapterTitleName)
        assertTrue(store.book("PSA")!!.hasChapterName)
        assertFalse(store.book("JHN")!!.hasChapterName)
        assertEquals("Salmo 23:1", store.format(VerseRef("PSA", 23, 1)))
        assertEquals("Giovanni 3", store.format(ChapterRef("JHN", 3)))
        assertEquals("1 Cor 13:4", store.format(VerseRef("1CO", 13, 4), short = true))
    }

    @Test fun psalmTitlesAreChapterTitles() {
        assertEquals("Salmo di Davide", store.chapter(ChapterRef("PSA", 23))!!.title)
        assertEquals("Il Signore è il mio pastore: nulla mi mancherà.", store.verse(VerseRef("PSA", 23, 1))!!.original)
        assertNull(store.chapter(ChapterRef("PSA", 1))!!.title)
        assertNull(store.chapter(ChapterRef("JHN", 3))!!.title)
    }

    @Test fun theEditionKeepsItsOwnVerseNumbers() {
        assertEquals(VerseRef("PSA", 13, 6), store.lastVerse(ChapterRef("PSA", 13)))
        assertEquals(4, store.book("MAL")!!.chapterCount)
    }

    @Test fun theTextIsCleaned() {
        assertEquals("Nel principio Iddio creò il cielo e la terra.", store.verse(VerseRef("GEN", 1, 1))!!.original)
        assertTrue(store.verse(VerseRef("MRK", 15, 26))!!.original.endsWith("in questa maniera: IL RE DE' GIUDEI."))
        assertTrue(store.verse(VerseRef("GEN", 45, 13))!!.original.startsWith("Rapportate adunque a mio padre"))
    }

    @Test fun italianReferencesParse() {
        val parser = ReferenceParser(store)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("gv 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("giovanni 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("Giovanni 3.16")!!.target)
        assertEquals(VerseRef("PSA", 23, 1), parser.parse("sal 23")!!.target)
        assertEquals(VerseRef("PSA", 23, 4), parser.parse("salmo 23:4")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("1 cor 13")!!.target)
        assertEquals(VerseRef("1CO", 13, 4), parser.parse("1cor 13:4")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("prima corinzi 13")!!.target)
        assertEquals(VerseRef("1SA", 3, 1), parser.parse("i samuele 3")!!.target)
        assertEquals(VerseRef("2KI", 2, 1), parser.parse("secondo re 2")!!.target)
        assertEquals(VerseRef("GEN", 1, 1), parser.parse("Genesi 1")!!.target)
        assertEquals(VerseRef("GEN", 1, 3), parser.parse("gen 1:3")!!.target)
        assertEquals(VerseRef("EXO", 20, 1), parser.parse("es 20")!!.target)
        assertEquals(VerseRef("JOS", 1, 1), parser.parse("giosue 1")!!.target)
        assertEquals(VerseRef("REV", 22, 21), parser.parse("ap 22:21")!!.target)
        assertEquals(VerseRef("ACT", 2, 1), parser.parse("at 2")!!.target)
        assertEquals(VerseRef("JAS", 1, 5), parser.parse("gc 1:5")!!.target)
        assertEquals(VerseRef("JDG", 5, 1), parser.parse("gdc 5")!!.target)
        assertEquals(VerseRef("JON", 1, 1), parser.parse("gna 1")!!.target)
        assertEquals(VerseRef("JUD", 1, 5), parser.parse("gd 5")!!.target)
        assertEquals(VerseRef("1CH", 1, 1), parser.parse("1 croniche 1")!!.target)
    }

    @Test fun englishAbbreviationsAreNotTheEditions() {
        val parser = ReferenceParser(store)
        assertNull(parser.parse("rev 1"))
        assertNull(parser.parse("matthew 5"))
        assertNull(parser.parse("amore"))
        assertNull(parser.parse("signore"))
    }

    @Test fun searchIgnoresAccents() = runBlocking {
        val search = BibleSearch(store)
        val plain = search.search("perciocche iddio ha tanto amato")
        assertEquals(listOf(VerseRef("JHN", 3, 16)), plain.hits.map { it.ref })
        val range = plain.hits[0].ranges[0]
        assertEquals("Perciocchè Iddio ha tanto amato", plain.hits[0].text.substring(range.first, range.last + 1))
        assertEquals(listOf(VerseRef("JHN", 3, 16)), search.search("Perciocchè Iddio ha tanto amato").hits.map { it.ref })
        val mose = search.search("mose").totalCount
        assertEquals(mose, search.search("Mosè").totalCount)
        assertTrue(mose > 500)
    }

    @Test fun searchKeepsWholeWordsAndWordEndings() = runBlocking {
        val search = BibleSearch(store)
        for (hit in search.search("amo").hits.take(50)) {
            for (r in hit.ranges) assertTrue(hit.text.substring(r.first, r.last + 1).lowercase() in setOf("amo", "amò"))
        }
        val john = search.search("unigenit*").hits.first { it.ref == VerseRef("JHN", 3, 16) }
        assertEquals("unigenit", john.text.substring(john.ranges[0].first, john.ranges[0].last + 1))
    }
}
