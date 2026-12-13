package com.manugames.geneva.core

import java.io.File
import java.io.InputStream
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.json.Json

/** Where the bundled files come from: the app's assets, or a folder in tests. */
fun interface DataSource {
    /** The file's bytes, or null when it is not there. */
    fun open(name: String): InputStream?

    companion object {
        fun directory(dir: File): DataSource = DataSource { name ->
            File(dir, name).takeIf { it.isFile }?.inputStream()
        }
    }
}

internal val dataJson = Json { ignoreUnknownKeys = true }

class MissingBibleData(message: String) : Exception(message)

/**
 * The Bible text. Book files load on first use and the eight used most recently stay in
 * memory. Safe to use from any thread; lookups are synchronous (a book is a few
 * milliseconds).
 */
class BibleStore(private val source: DataSource) {
    val edition: String
    val sourceLine: String
    val books: List<BookInfo>

    /** The text's language code, or null for the English app's own data. */
    val language: String?

    /** Search ignores accents (a sibling edition) instead of folding the 1599 letters. */
    val foldsAccents: Boolean

    /** Whether the edition has a "Modern letters" spelling to switch to. */
    val hasModernLetters: Boolean

    /** Words typed before a numbered book, if the edition gives its own. */
    val ordinals: Map<String, String>?

    /** Chapters whose text is another translation's, by book or "BOOK chapter". */
    val chapterEditions: Map<String, String>
    private val byId: Map<String, BookInfo>
    private val cache = object : LinkedHashMap<String, BookText?>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, BookText?>?): Boolean = size > 8
    }

    init {
        val index = source.open("bible-index.json")?.use { stream ->
            dataJson.decodeFromString<BibleIndex>(stream.readBytes().decodeToString())
        } ?: throw MissingBibleData("bible-index.json is missing")
        edition = index.edition
        sourceLine = index.source
        books = index.books
        language = index.language
        foldsAccents = index.searchFold == "accents"
        hasModernLetters = index.modernLetters ?: true
        ordinals = index.ordinals
        chapterEditions = index.chapterEditions ?: emptyMap()
        byId = books.associateBy { it.id }
    }

    val oldTestament: List<BookInfo> get() = books.filter { it.isOldTestament }
    val newTestament: List<BookInfo> get() = books.filter { !it.isOldTestament }

    fun book(id: String): BookInfo? = byId[id]

    /** The translation a chapter's text actually is: the edition, unless the index names another. */
    fun editionOf(ref: ChapterRef): String =
        chapterEditions["${ref.book} ${ref.chapter}"] ?: chapterEditions[ref.book] ?: edition

    /** The whole text of a book, or null when its file cannot be read. */
    fun text(bookID: String): BookText? {
        if (bookID !in byId) return null
        synchronized(cache) {
            if (cache.containsKey(bookID)) return cache[bookID]
        }
        val loaded = try {
            source.open("bible-$bookID.json")?.use { stream ->
                dataJson.decodeFromString<BookText>(stream.readBytes().decodeToString())
            }
        } catch (_: Exception) {
            null
        }
        synchronized(cache) { cache[bookID] = loaded }
        return loaded
    }

    fun chapter(ref: ChapterRef): Chapter? = text(ref.book)?.chapter(ref.chapter)

    fun verse(ref: VerseRef): Verse? = chapter(ref.chapterRef)?.verse(ref.verse)

    fun contains(ref: ChapterRef): Boolean {
        val book = byId[ref.book] ?: return false
        return ref.chapter in 1..book.chapterCount
    }

    val firstChapter: ChapterRef get() = ChapterRef(books.first().id, 1)
    val lastChapter: ChapterRef get() = books.last().let { ChapterRef(it.id, it.chapterCount) }

    /** The chapter after this one, crossing books; null after the last. */
    fun nextChapter(ref: ChapterRef): ChapterRef? {
        val book = byId[ref.book] ?: return null
        if (ref.chapter < book.chapterCount) return ChapterRef(ref.book, ref.chapter + 1)
        val next = books.getOrNull(books.indexOf(book) + 1) ?: return null
        return ChapterRef(next.id, 1)
    }

    /** The chapter before this one, crossing books; null before the first. */
    fun previousChapter(ref: ChapterRef): ChapterRef? {
        val book = byId[ref.book] ?: return null
        if (ref.chapter > 1) return ChapterRef(ref.book, ref.chapter - 1)
        val previous = books.getOrNull(books.indexOf(book) - 1) ?: return null
        return ChapterRef(previous.id, previous.chapterCount)
    }

    fun firstVerse(ref: ChapterRef): VerseRef =
        VerseRef(ref.book, ref.chapter, chapter(ref)?.verses?.firstOrNull()?.n ?: 1)

    fun lastVerse(ref: ChapterRef): VerseRef {
        val fromText = chapter(ref)?.verses?.lastOrNull()?.n
        val fromIndex = byId[ref.book]?.verseCounts?.getOrNull(ref.chapter - 1)
        return VerseRef(ref.book, ref.chapter, fromText ?: fromIndex ?: 1)
    }

    fun nextVerse(ref: VerseRef): VerseRef? {
        val verses = chapter(ref.chapterRef)?.verses ?: return null
        verses.firstOrNull { it.n > ref.verse }?.let { return VerseRef(ref.book, ref.chapter, it.n) }
        return nextChapter(ref.chapterRef)?.let { firstVerse(it) }
    }

    fun previousVerse(ref: VerseRef): VerseRef? {
        val verses = chapter(ref.chapterRef)?.verses ?: return null
        verses.lastOrNull { it.n < ref.verse }?.let { return VerseRef(ref.book, ref.chapter, it.n) }
        return previousChapter(ref.chapterRef)?.let { lastVerse(it) }
    }

    /** The nearest real verse: an unknown book goes to Genesis 1:1, and verse numbers can skip. */
    fun resolve(ref: VerseRef): VerseRef {
        val book = byId[ref.book] ?: return firstVerse(firstChapter)
        val chapterNumber = ref.chapter.coerceIn(1, book.chapterCount)
        val chapterRef = ChapterRef(book.id, chapterNumber)
        val verses = chapter(chapterRef)?.verses
        if (verses.isNullOrEmpty()) {
            val count = book.verseCounts[chapterNumber - 1].coerceAtLeast(1)
            return VerseRef(book.id, chapterNumber, ref.verse.coerceIn(1, count))
        }
        if (chapterNumber != ref.chapter) return VerseRef(book.id, chapterNumber, verses.first().n)
        val verse = verses.firstOrNull { it.n >= ref.verse } ?: verses.last()
        return VerseRef(book.id, chapterNumber, verse.n)
    }

    /** "Genesis 1:3" / "Gen 1:3"; Psalms read "Psalm 23:1". */
    fun format(ref: VerseRef, short: Boolean = false): String =
        byId[ref.book]?.format(ref, short) ?: ref.toString()

    /** "Genesis 1" / "Psalm 23". */
    fun format(ref: ChapterRef, short: Boolean = false): String =
        byId[ref.book]?.format(ref.chapter, short) ?: ref.toString()

    /** Credits shown on the About screen. */
    fun attribution(): String? = source.open("ATTRIBUTION.txt")?.use { it.readBytes().decodeToString() }

    /** The full text of the open-source licences the app is built under. */
    fun licenses(): String? = source.open("LICENSES.txt")?.use { it.readBytes().decodeToString() }

    /** The raw bytes of a bundled file (timing files). */
    internal fun open(name: String): InputStream? = source.open(name)
}
