package com.manugames.geneva.audio

import com.manugames.geneva.core.AppModel
import com.manugames.geneva.core.BookInfo
import com.manugames.geneva.core.ChapterRef

/**
 * What Android Auto lists and what choosing a row does: the Android side of
 * Geneva/CarPlay/CarPlayLibrary.swift. Plain Kotlin over the app's model, so the tree is tested
 * without a car; `PlaybackService` turns each node into a Media3 `MediaItem`.
 *
 * Android Auto shows the root's folders as tabs and does not allow playable rows beside them,
 * so the root is the two testaments (CarPlay's fallback for a car with few rows), and each opens
 * with "Resume" and where it goes on, then its books. A book lists its chapters; a book of more
 * than `RUN_LENGTH` chapters comes as runs ("Psalm 1–100"). A chapter plays from its first verse
 * through the phone's own listening session, so the reader opens at the verse heard in the car.
 * Every phrase is one the app already has, so the sibling editions need no new translations.
 */
class CarLibrary(private val model: AppModel, private val words: Words) {
    /** The app's phrases, from the edition's resources. */
    data class Words(
        val oldTestament: String,
        val newTestament: String,
        val resume: String,
        val noRecording: String,
        val playing: String,
    )

    /** One row: a folder (`browsable`) or something to play. */
    data class Node(
        val id: String,
        val title: String,
        val subtitle: String? = null,
        val browsable: Boolean = false,
        val playable: Boolean = false,
    )

    private val store get() = model.store
    private val listening get() = model.listening

    val root = Node(ROOT, store.edition, browsable = true)

    /** Android Auto's "recent" root and the system's playback resumption: Resume alone. */
    val recentRoot = Node(RECENT, words.resume, browsable = true)

    fun children(parentId: String): List<Node>? = when {
        parentId == ROOT -> listOf(
            Node(OLD, words.oldTestament, browsable = true),
            Node(NEW, words.newTestament, browsable = true),
        )
        parentId == RECENT -> listOfNotNull(resume())
        parentId == OLD -> listOfNotNull(resume()) + store.oldTestament.map(::book)
        parentId == NEW -> listOfNotNull(resume()) + store.newTestament.map(::book)
        parentId.startsWith(BOOK) -> bookChildren(parentId.removePrefix(BOOK))
        parentId.startsWith(RUN) -> runChildren(parentId.removePrefix(RUN))
        else -> null
    }

    /** The node with `id`, for Android Auto's search for one item. */
    fun item(id: String): Node? = when {
        id == ROOT -> root
        id == RECENT -> recentRoot
        id == RESUME -> resume()
        id == OLD || id == NEW -> children(ROOT)?.firstOrNull { it.id == id }
        id.startsWith(BOOK) -> store.book(id.removePrefix(BOOK))?.let(::book)
        id.startsWith(CHAPTER) -> chapterRef(id)?.let(::chapter)
        else -> null
    }

    /** "Resume" and where it goes on: the chapter being heard, or the verse listening stopped at. */
    fun resume(): Node? {
        val detail = when {
            listening.isActive -> listening.currentVerse?.let { store.format(it.chapterRef) }
            else -> listening.resumePoint?.let { store.format(it.verse) }
        } ?: return null
        return Node(RESUME, words.resume, detail, playable = true)
    }

    private fun book(book: BookInfo): Node {
        val recorded = listening.timing.hasTiming(book.id)
        val subtitle = when {
            !recorded -> words.noRecording
            listening.isActive && listening.currentVerse?.book == book.id -> words.playing
            else -> null
        }
        return Node(BOOK + book.id, book.name, subtitle, browsable = recorded)
    }

    private fun bookChildren(id: String): List<Node>? {
        val book = store.book(id) ?: return null
        if (!listening.timing.hasTiming(id)) return emptyList()
        val count = maxOf(book.chapterCount, 1)
        if (count <= RUN_LENGTH) return (1..count).map { chapter(ChapterRef(id, it)) }
        // More chapters than one list should hold (Psalms has 150): one row per run of them.
        return (1..count step RUN_LENGTH).map { first ->
            val last = minOf(first + RUN_LENGTH - 1, count)
            Node("$RUN$id/$first-$last", runTitle(book, first, last), playingIn(id, first..last), browsable = true)
        }
    }

    private fun runChildren(key: String): List<Node>? {
        val id = key.substringBefore('/')
        val range = key.substringAfter('/').split('-').mapNotNull { it.toIntOrNull() }
        val book = store.book(id) ?: return null
        if (range.size != 2 || range[0] < 1 || range[1] > book.chapterCount || range[0] > range[1]) return null
        return (range[0]..range[1]).map { chapter(ChapterRef(id, it)) }
    }

    /** "Psalm 1–100". */
    private fun runTitle(book: BookInfo, first: Int, last: Int): String = store.format(ChapterRef(book.id, first)) + "–$last"

    private fun playingIn(book: String, chapters: IntRange): String? {
        val verse = listening.currentVerse ?: return null
        return if (listening.isActive && verse.book == book && verse.chapter in chapters) words.playing else null
    }

    private fun chapter(ref: ChapterRef): Node {
        val heard = listening.isActive && listening.currentVerse?.chapterRef == ref
        return Node(chapterID(ref), store.format(ref), if (heard) words.playing else null, playable = true)
    }

    /**
     * Carries out a choice made in the car: a chapter plays from its first verse, "Resume" goes on
     * where listening stopped (never having listened, from the place being read). Returns false
     * when nothing could start (`listening.problem` says why) or the id is not one of ours.
     */
    fun play(id: String): Boolean {
        if (id == RESUME) {
            if (listening.isActive) return listening.isPlaying || listening.resume()
            if (listening.resume()) return true
            if (listening.problem != null) return false
            return listening.start(model.position)
        }
        val ref = chapterRef(id) ?: return false
        if (!listening.canListen(store.firstVerse(ref))) return false
        return listening.start(store.firstVerse(ref))
    }

    private fun chapterRef(id: String): ChapterRef? {
        if (!id.startsWith(CHAPTER)) return null
        val book = id.removePrefix(CHAPTER).substringBefore('/')
        val n = id.substringAfterLast('/').toIntOrNull() ?: return null
        val ref = ChapterRef(book, n)
        return if (store.contains(ref)) ref else null
    }

    /** The folders whose rows change when listening moves into `chapter` (or stops). */
    fun parentsShowing(chapter: ChapterRef?): List<String> {
        val parents = mutableListOf(RECENT, OLD, NEW)
        if (chapter != null) {
            val book = store.book(chapter.book)
            parents += BOOK + chapter.book
            if (book != null && book.chapterCount > RUN_LENGTH) {
                val first = (chapter.chapter - 1) / RUN_LENGTH * RUN_LENGTH + 1
                parents += "$RUN${chapter.book}/$first-${minOf(first + RUN_LENGTH - 1, book.chapterCount)}"
            }
        }
        return parents
    }

    companion object {
        const val ROOT = "root"
        const val RECENT = "recent"
        const val RESUME = "resume"
        const val OLD = "testament/old"
        const val NEW = "testament/new"
        const val BOOK = "book/"
        const val RUN = "run/"
        const val CHAPTER = "chapter/"

        /** The longest list of chapters in one row: the longest book but Psalms fits. */
        const val RUN_LENGTH = 100

        fun chapterID(ref: ChapterRef): String = "$CHAPTER${ref.book}/${ref.chapter}"
    }
}
