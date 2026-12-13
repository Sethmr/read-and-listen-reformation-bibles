package com.manugames.geneva.core

import java.io.File
import java.text.Normalizer
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class Bookmark(val ref: VerseRef, val created: Long)

@Serializable
data class Highlight(val ref: VerseRef, val color: HighlightColor, val created: Long)

/** A reader's own note on one verse: plain text, kept exactly as typed. */
@Serializable
data class PersonalNote(val ref: VerseRef, val text: String, val created: Long, val modified: Long)

enum class NoteOrder(val displayName: String) {
    newestFirst("Newest first"), bibleOrder("Bible order")
}

/**
 * Everything the reader saves on verses. An immutable value: every change returns a new one.
 * A port of GenevaCore/Sources/GenevaCore/SavedLibrary.swift.
 */
@Serializable
data class SavedLibrary(
    val schema: Int = 1,
    /** Newest first. */
    val bookmarks: List<Bookmark> = emptyList(),
    /** Canonical order. */
    val highlights: List<Highlight> = emptyList(),
    /** Canonical order, at most one per verse. */
    val notes: List<PersonalNote> = emptyList(),
) {
    fun isBookmarked(ref: VerseRef): Boolean = bookmarks.any { it.ref == ref }

    fun addBookmark(ref: VerseRef, date: Long): SavedLibrary =
        if (isBookmarked(ref)) this else copy(bookmarks = listOf(Bookmark(ref, date)) + bookmarks)

    fun removeBookmark(ref: VerseRef): SavedLibrary = copy(bookmarks = bookmarks.filter { it.ref != ref })

    fun highlightColor(ref: VerseRef): HighlightColor? = highlights.firstOrNull { it.ref == ref }?.color

    fun setHighlight(color: HighlightColor, ref: VerseRef, date: Long): SavedLibrary =
        copy(highlights = (highlights.filter { it.ref != ref } + Highlight(ref, color, date)).sortedBy { it.ref })

    fun removeHighlight(ref: VerseRef): SavedLibrary = copy(highlights = highlights.filter { it.ref != ref })

    /** Verse number to colour, for one chapter. */
    fun highlights(chapter: ChapterRef): Map<Int, HighlightColor> =
        highlights.filter { it.ref.chapterRef == chapter }.associate { it.ref.verse to it.color }

    fun note(ref: VerseRef): PersonalNote? = notes.firstOrNull { it.ref == ref }

    /** Empty or whitespace-only text deletes the note. An edit keeps `created`. */
    fun setNote(text: String, ref: VerseRef, date: Long): SavedLibrary {
        if (text.isBlank()) return removeNote(ref)
        val existing = note(ref)
        if (existing?.text == text) return this
        val note = PersonalNote(ref, text, existing?.created ?: date, date)
        return copy(notes = (notes.filter { it.ref != ref } + note).sortedBy { it.ref })
    }

    fun removeNote(ref: VerseRef): SavedLibrary = copy(notes = notes.filter { it.ref != ref })

    fun notes(order: NoteOrder): List<PersonalNote> = when (order) {
        NoteOrder.bibleOrder -> notes
        NoteOrder.newestFirst -> notes.sortedByDescending { it.modified }
    }

    /** Notes whose text contains `query`, ignoring case and accents. Empty query: all. */
    fun searchNotes(query: String, order: NoteOrder): List<PersonalNote> {
        val needle = plain(query.trim())
        if (needle.isEmpty()) return notes(order)
        return notes(order).filter { needle in plain(it.text) }
    }

    /** Verse numbers of a chapter that carry a note. */
    fun notedVerses(chapter: ChapterRef): Set<Int> =
        notes.filter { it.ref.chapterRef == chapter }.map { it.ref.verse }.toSet()

    companion object {
        private val marks = Regex("\\p{Mn}+")
        private fun plain(s: String): String = marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase()
    }
}

/** What is remembered between launches besides the library. */
@Serializable
data class ReadingState(
    val position: VerseRef = VerseRef("GEN", 1, 1),
    /** The first word on the page when the page begins inside `position`; null when it begins the verse. */
    val positionWord: Int? = null,
    val backStack: List<VerseRef> = emptyList(),
    val listening: ListeningPosition? = null,
    /** What the rating prompt remembers (`RatingGate`); null until there is something. */
    @Serializable(with = LenientRatingSerializer::class)
    val rating: RatingRecord? = null,
)

/** Small JSON files in the app's private folder. A file that cannot be read is left alone. */
class SaveFiles(private val directory: File?) {
    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    inline fun <reified T> load(name: String, default: T): T {
        val file = file(name) ?: return default
        if (!file.isFile) return default
        return try {
            json.decodeFromString<T>(file.readText())
        } catch (_: Exception) {
            // Keep the unreadable file aside rather than writing over it.
            runCatching { file.copyTo(File(file.path + ".unreadable"), overwrite = true) }
            default
        }
    }

    inline fun <reified T> save(name: String, value: T): Boolean {
        val file = file(name) ?: return true
        return try {
            val temp = File(file.path + ".tmp")
            temp.writeText(json.encodeToString(value))
            temp.renameTo(file) || run { file.writeText(temp.readText()); temp.delete(); true }
        } catch (_: Exception) {
            false
        }
    }

    fun file(name: String): File? = directory?.let { dir ->
        dir.mkdirs()
        File(dir, name)
    }
}
