package com.manugames.geneva

import com.manugames.geneva.core.BibleStore
import com.manugames.geneva.core.DataSource
import com.manugames.geneva.core.Glossary
import com.manugames.geneva.core.VerseRef
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The glossary from tools/build_glossary.py and its lookup. The Swift twin is GlossaryTests.swift. */
class GlossaryTests {
    private val resources = File(System.getProperty("geneva.resources") ?: error("geneva.resources is not set"))
    private val repo = resources.absoluteFile.parentFile!!.parentFile!!
    private val glossary = Glossary.decode(File(repo, "Geneva/Resources/glossary.json").readText())!!

    private fun meaning(word: String, verse: VerseRef? = null) = glossary.entry(word, verse)?.meaning

    @Test fun wordsAreLookedUpWithoutTheirPunctuation() {
        assertEquals("wot", Glossary.normalize("Wot,"))
        assertEquals("sith", Glossary.normalize("“Sith"))
        assertEquals("bewray", Glossary.normalize("(bewray)"))
        assertEquals("twas", Glossary.normalize("’twas’"))
        assertEquals("", Glossary.normalize("12"))
    }

    @Test fun theListIsThereInOrderOfUse() {
        assertTrue(glossary.entries.size >= 250)
        assertEquals(glossary.entries.map { it.count }.sortedDescending(), glossary.entries.map { it.count })
        assertTrue(glossary.entries.all { e -> e.count > 0 && e.forms.all { Glossary.normalize(it) == it } })
    }

    @Test fun oldWordsAndTheirForms() {
        assertEquals("know", meaning("wot"))
        assertEquals("know", meaning("Wote"))
        assertEquals("knew", meaning("wist"))
        assertEquals("since", meaning("Sith"))
        assertEquals("reveal, give away", meaning("bewrayeth"))
        assertEquals("helped", meaning("holpen"))
        assertEquals("two", meaning("twaine;"))
    }

    @Test fun inflectionsTheListDoesNotHold() {
        assertEquals("know", meaning("wotteth"))
        assertEquals("know", meaning("wottest"))
        assertEquals("reveal, give away", meaning("bewrayed"))
        assertEquals("despise, scorn", meaning("contemneth"))
        // Not a verb marked to inflect: "folding" is not a sheepfold.
        assertNull(meaning("folding"))
    }

    @Test fun bothSpellingsFindTheWord() {
        assertEquals("made without yeast", meaning("vnleauened"))
        assertEquals("secretly", meaning("priuily"))
    }

    @Test fun aSenseLimitedToSomeVersesIsUsedOnlyThere() {
        assertEquals("privy, drain", meaning("draught", VerseRef("MAT", 15, 17)))
        assertEquals("a haul of fish", meaning("draught", VerseRef("LUK", 5, 4)))
        assertEquals("a haul of fish", meaning("draught"))
        assertEquals("ploughing", meaning("earing", VerseRef("GEN", 45, 6)))
        assertNull(meaning("earing", VerseRef("JOB", 42, 11)))
        assertEquals("gladly", meaning("faine", VerseRef("LUK", 15, 16)))
        assertEquals("pretend", meaning("faine", VerseRef("LUK", 20, 20)))
        assertNull(meaning("earnest", VerseRef("ACT", 12, 5)))
    }

    @Test fun ordinaryWordsAreNotInIt() {
        for (word in listOf("the", "love", "Lord", "", "—", "Jerusalem", "wotan")) assertNull(word, glossary.entry(word))
    }

    @Test fun theFallbackFindsNothingItShouldNotInTheText() {
        val store = BibleStore(DataSource.directory(resources))
        val forms = glossary.entries.flatMap { it.forms }.toSet()
        val words = mutableSetOf<String>()
        for (book in store.books) for (chapter in store.text(book.id)!!.chapters) for (verse in chapter.verses) {
            for (text in listOf(verse.original, verse.modern ?: verse.original)) text.split(" ").forEach { words += Glossary.normalize(it) }
        }
        val guessed = (words - forms).filter { glossary.entry(it) != null }.toSet()
        assertEquals(ALLOWED_GUESSES, guessed)
    }

    @Test fun aFileThisVersionCannotReadGivesNoGlossary() {
        assertNull(Glossary.decode("{}"))
        assertNull(Glossary.decode("""{"schemaVersion":2,"entries":[]}"""))
        val json = """{"schemaVersion":1,"entries":[{"word":"a","meaning":"x","forms":["aaa"],"verses":["GEN one"]},{"word":"b","meaning":"y","forms":["bbb"]}]}"""
        assertEquals(listOf("b"), Glossary.decode(json)?.entries?.map { it.word })
    }

    companion object {
        /** Words of the text found only by taking an ending off, each checked by hand. Same list as the Swift test. */
        val ALLOWED_GUESSES: Set<String> = setOf()
    }
}
