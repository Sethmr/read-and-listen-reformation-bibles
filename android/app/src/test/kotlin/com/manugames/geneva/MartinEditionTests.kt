package com.manugames.geneva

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
 * The French sibling edition (docs/SIBLINGS.md): the Bible Martin 1744 data built by
 * tools/edition_text.py. The same checks as SiblingEditionTests (Spanish), with the French
 * edition's names, abbreviations, punctuation and numbering (the psalm titles are verse 1). The
 * Swift twin is GenevaCore/Tests/GenevaCoreTests/MartinEditionTests.swift.
 */
class MartinEditionTests {
    private val folder = File(System.getProperty("geneva.editions") ?: "", "martin/Bundle")
    private val store by lazy { BibleStore(DataSource.directory(folder)) }

    @Before fun theEditionIsBuilt() {
        assumeTrue("Editions/martin/Bundle is not built", File(folder, "bible-index.json").isFile)
    }

    @Test fun theEditionDescribesItself() {
        assertEquals(66, store.books.size)
        assertEquals("Bible Martin 1744", store.edition)
        assertEquals("fr", store.language)
        assertTrue(store.foldsAccents)
        assertFalse(store.hasModernLetters)
        assertEquals(1189, store.books.sumOf { it.chapterCount })
        assertEquals(31_166, store.books.sumOf { it.verseCounts.sum() })
    }

    @Test fun namesAndReferencesAreTheEditionsOwn() {
        assertEquals("Genèse", store.book("GEN")!!.name)
        assertEquals("Esaïe", store.book("ISA")!!.name)
        assertEquals("Psaume", store.book("PSA")!!.chapterTitleName)
        assertTrue(store.book("PSA")!!.hasChapterName)
        assertFalse(store.book("JHN")!!.hasChapterName)
        assertEquals("Psaume 23:1", store.format(VerseRef("PSA", 23, 1)))
        assertEquals("Jean 3", store.format(ChapterRef("JHN", 3)))
        assertEquals("1 Co 13:4", store.format(VerseRef("1CO", 13, 4), short = true))
    }

    @Test fun psalmTitlesAreVerseOne() {
        assertNull(store.chapter(ChapterRef("PSA", 23))!!.title)
        assertEquals("Psaume de David. L’Eternel est mon berger, je n’aurai point de disette.", store.verse(VerseRef("PSA", 23, 1))!!.original)
        assertTrue(store.verse(VerseRef("PSA", 133, 1))!!.original.startsWith("Cantique de Mahaloth, de David. "))
    }

    @Test fun aVerseSlotTheSourceLeavesEmptyIsLeftOut() {
        assertEquals(VerseRef("PSA", 69, 36), store.lastVerse(ChapterRef("PSA", 69)))
        assertEquals(VerseRef("PSA", 102, 28), store.lastVerse(ChapterRef("PSA", 102)))
    }

    @Test fun frenchReferencesParse() {
        val parser = ReferenceParser(store)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("jn 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("jean 3:16")!!.target)
        assertEquals(VerseRef("JHN", 3, 16), parser.parse("Jean 3.16")!!.target)
        assertEquals(VerseRef("1JN", 4, 8), parser.parse("1 jean 4:8")!!.target)
        assertEquals(VerseRef("PSA", 23, 1), parser.parse("ps 23")!!.target)
        assertEquals(VerseRef("PSA", 23, 4), parser.parse("psaume 23:4")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("1 co 13")!!.target)
        assertEquals(VerseRef("1CO", 13, 1), parser.parse("première corinthiens 13")!!.target)
        assertEquals(VerseRef("2KI", 2, 1), parser.parse("2e rois 2")!!.target)
        assertEquals(VerseRef("GEN", 1, 3), parser.parse("genese 1:3")!!.target)
        assertEquals(VerseRef("ISA", 53, 1), parser.parse("ésaïe 53")!!.target)
        assertEquals(VerseRef("REV", 22, 21), parser.parse("ap 22:21")!!.target)
        assertEquals(VerseRef("JAS", 1, 5), parser.parse("jc 1:5")!!.target)
        assertEquals(VerseRef("JUD", 1, 5), parser.parse("jude 5")!!.target)
        assertEquals(VerseRef("HEB", 11, 1), parser.parse("hé 11:1")!!.target)
    }

    @Test fun englishAbbreviationsAreNotTheEditions() {
        val parser = ReferenceParser(store)
        assertNull(parser.parse("rev 1"))
        assertNull(parser.parse("matthew 5"))
        assertNull(parser.parse("amour"))
        assertNull(parser.parse("eternel"))
    }

    @Test fun searchIgnoresAccents() = runBlocking {
        val search = BibleSearch(store)
        val plain = search.search("eternel est mon berger")
        assertEquals(listOf(VerseRef("PSA", 23, 1)), plain.hits.map { it.ref })
        val range = plain.hits[0].ranges[0]
        assertEquals("Eternel est mon berger", plain.hits[0].text.substring(range.first, range.last + 1))
        assertEquals(listOf(VerseRef("PSA", 23, 1)), search.search("Éternel est mon berger").hits.map { it.ref })
        val pere = search.search("pere").totalCount
        assertEquals(pere, search.search("père").totalCount)
        assertTrue(pere > 500)
    }

    @Test fun searchCrossesFrenchPunctuation() = runBlocking {
        val search = BibleSearch(store)
        // Genesis 1:3: "Et Dieu dit : Que la lumière soit ; et la lumière fut.", narrow no-break spaces.
        val hit = search.search("dieu dit que la lumiere soit").hits.first { it.ref == VerseRef("GEN", 1, 3) }
        assertEquals("Dieu dit : Que la lumière soit", hit.text.substring(hit.ranges[0].first, hit.ranges[0].last + 1))
    }

    @Test fun searchKeepsWholeWordsAndWordEndings() = runBlocking {
        val search = BibleSearch(store)
        for (hit in search.search("aime").hits.take(50)) {
            for (r in hit.ranges) assertTrue(hit.text.substring(r.first, r.last + 1).lowercase() in setOf("aime", "aimé"))
        }
        val john = search.search("aim*").hits.first { it.ref == VerseRef("JHN", 3, 16) }
        assertEquals("aim", john.text.substring(john.ranges[0].first, john.ranges[0].last + 1))
    }

    @Test fun exodus10SecondChroniclesAndJobAreMartinsOwnText() {
        // CrossWire's module has Ostervald's text there; the build replaces it with Martin's own,
        // transcribed from the 1744 printing (Editions/martin/1744, edition.json "supplement").
        assertTrue(store.chapterEditions.isEmpty())
        assertEquals("Bible Martin 1744", store.editionOf(ChapterRef("JOB", 1)))
        assertEquals("Bible Martin 1744", store.editionOf(ChapterRef("EXO", 10)))
        assertNull(store.chapter(ChapterRef("EXO", 10))!!.title)
        assertNull(store.chapter(ChapterRef("2CH", 36))!!.title)
        assertNull(store.chapter(ChapterRef("JOB", 42))!!.title)
        assertEquals("Il y avait au pays de Huts un homme appelé Job\u202F; et cet homme était intègre et droit, craignant Dieu, et se détournant du mal.", store.verse(VerseRef("JOB", 1, 1))!!.original)
        assertTrue(store.verse(VerseRef("EXO", 10, 1))!!.original.startsWith("Et l\u2019Eternel dit à Moïse\u202F: va vers Pharaon, car j\u2019ai endurci son coeur"))
        // Ostervald writes "Éternel"; Martin, as printed in 1744, "Eternel".
        var verses = 0
        for ((book, chapters) in listOf("EXO" to listOf(10), "2CH" to (1..36).toList(), "JOB" to (1..42).toList())) {
            for (c in chapters) for (v in store.chapter(ChapterRef(book, c))!!.verses) {
                verses += 1
                assertFalse("$book $c:${v.n}", v.original.contains("Éternel"))
            }
        }
        assertEquals(1921, verses)
    }
}
