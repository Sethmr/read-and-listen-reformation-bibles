package com.manugames.geneva.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// The data contract is docs/DATA_FORMAT.md. These types decode exactly the files the iOS app
// bundles; the Swift originals are in GenevaCore/Sources/GenevaCore/Models.swift.

/** One book as listed in `bible-index.json`. */
@Serializable
data class BookInfo(
    val id: String,
    val ordinal: Int,
    val name: String,
    val longName: String,
    val abbrev: String,
    /** "OT" or "NT". */
    val testament: String,
    val verseCounts: List<Int>,
    /** What a reader may type for this book in a reference search, when the edition lists its own (a sibling does). */
    val aliases: List<String>? = null,
    /** The word for one chapter of this book where it is not the book's name: "Salmo". */
    val chapterName: String? = null,
) {
    val chapterCount: Int get() = verseCounts.size
    val isOldTestament: Boolean get() = testament == "OT"

    /** "Psalm" for the Psalms (one psalm is a chapter), else the book name. */
    val chapterTitleName: String get() = chapterName ?: if (id == "PSA") "Psalm" else name

    /** True when a chapter is headed by its own word and number ("Psalm 23"), not "Chapter 23". */
    val hasChapterName: Boolean get() = chapterName != null || id == "PSA"

    fun format(ref: VerseRef, short: Boolean = false): String =
        "${if (short) abbrev else chapterTitleName} ${ref.chapter}:${ref.verse}"

    fun format(chapter: Int, short: Boolean = false): String =
        "${if (short) abbrev else chapterTitleName} $chapter"
}

/** The 66 USFM codes in canonical order. */
object Canon {
    val bookIDs: List<String> = listOf(
        "GEN", "EXO", "LEV", "NUM", "DEU", "JOS", "JDG", "RUT", "1SA", "2SA", "1KI", "2KI",
        "1CH", "2CH", "EZR", "NEH", "EST", "JOB", "PSA", "PRO", "ECC", "SNG", "ISA", "JER",
        "LAM", "EZK", "DAN", "HOS", "JOL", "AMO", "OBA", "JON", "MIC", "NAM", "HAB", "ZEP",
        "HAG", "ZEC", "MAL", "MAT", "MRK", "LUK", "JHN", "ACT", "ROM", "1CO", "2CO", "GAL",
        "EPH", "PHP", "COL", "1TH", "2TH", "1TI", "2TI", "TIT", "PHM", "HEB", "JAS", "1PE",
        "2PE", "1JN", "2JN", "3JN", "JUD", "REV",
    )
    private val ordinals: Map<String, Int> = bookIDs.withIndex().associate { it.value to it.index + 1 }

    /** 1...66, or 1000 for an unknown id so unknown books sort last. */
    fun ordinal(bookID: String): Int = ordinals[bookID] ?: 1000
}

/** A chapter address: book id and chapter number. */
@Serializable
data class ChapterRef(val book: String, val chapter: Int) : Comparable<ChapterRef> {
    override fun compareTo(other: ChapterRef): Int {
        val a = Canon.ordinal(book)
        val b = Canon.ordinal(other.book)
        return if (a != b) a.compareTo(b) else chapter.compareTo(other.chapter)
    }

    override fun toString(): String = "$book $chapter"
}

/** A verse address, ordered canonically. */
@Serializable
data class VerseRef(val book: String, val chapter: Int, val verse: Int) : Comparable<VerseRef> {
    val chapterRef: ChapterRef get() = ChapterRef(book, chapter)

    override fun compareTo(other: VerseRef): Int {
        val c = chapterRef.compareTo(other.chapterRef)
        return if (c != 0) c else verse.compareTo(other.verse)
    }

    override fun toString(): String = "$book $chapter:$verse"
}

/** One verse. `modern` is absent when the modern-letters text equals the original. */
@Serializable
data class Verse(
    val n: Int,
    @SerialName("o") val original: String,
    @SerialName("m") val modern: String? = null,
) {
    /** The text to show: modern letters when asked and present, else the 1599 original. */
    fun text(modernLetters: Boolean): String = if (modernLetters) modern ?: original else original
}

@Serializable
data class Chapter(
    val n: Int,
    val verses: List<Verse>,
    /** A title the text itself gives the chapter, printed above verse 1 (a psalm's superscription). */
    @SerialName("t") val title: String? = null,
) {
    fun verse(number: Int): Verse? = verses.firstOrNull { it.n == number }
}

/** The text of one book (`bible-<ID>.json`). */
@Serializable
data class BookText(val id: String, val chapters: List<Chapter>) {
    fun chapter(n: Int): Chapter? {
        if (n >= 1 && n <= chapters.size && chapters[n - 1].n == n) return chapters[n - 1]
        return chapters.firstOrNull { it.n == n }
    }
}

/** `bible-index.json`. */
@Serializable
data class BibleIndex(
    val edition: String,
    val source: String,
    val books: List<BookInfo>,
    /** The text's language ("es"). Absent in the English index. */
    val language: String? = null,
    /** "accents": search ignores accents. Absent: the 1599 u/v and i/j folding. */
    val searchFold: String? = null,
    /** false when the edition has no "Modern letters" spelling to switch to. */
    val modernLetters: Boolean? = null,
    /** Words typed before a numbered book ("primera" to "1"). Absent: the English ones. */
    val ordinals: Map<String, String>? = null,
    /** Chapters whose text is another translation's ("JOB" or "EXO 10" to "Ostervald"). Absent: none. */
    val chapterEditions: Map<String, String>? = null,
)
