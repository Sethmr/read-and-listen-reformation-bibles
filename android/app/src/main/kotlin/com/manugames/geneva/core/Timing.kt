package com.manugames.geneva.core

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

// The voice pack: per-book word timings (`timing-<ID>.json`, docs/DATA_FORMAT.md "Voice pack").
// A port of GenevaCore/Sources/GenevaCore/VoicePack.swift. Nothing here plays audio.

/** One verse in a track: where to seek to start it and when each of its words is spoken. */
class VerseTiming(
    val chapter: Int,
    val verse: Int,
    /** Where to seek to start at this verse (track time, ms). */
    val startMs: Int,
    /** Flat `start, end` pairs, one pair per word of the verse (split on single spaces). */
    val wordTimes: IntArray,
) {
    val wordCount: Int get() = wordTimes.size / 2
    fun wordStartMs(word: Int): Int = wordTimes[2 * word]
    fun wordEndMs(word: Int): Int = wordTimes[2 * word + 1]

    /** The last word whose start is at or before `ms`, or null before the first word. */
    fun wordAt(ms: Int): Int? {
        var low = 0
        var high = wordCount // first word starting after ms
        while (low < high) {
            val mid = (low + high) / 2
            if (wordStartMs(mid) <= ms) low = mid + 1 else high = mid
        }
        return if (low == 0) null else low - 1
    }
}

/** One audio file and the verses it holds, in reading order. */
class TrackTiming(
    /** Audio file name without its extension (`GEN-001` for `GEN-001.m4a`). */
    val file: String,
    /** Length of the audio in ms. */
    val ms: Int,
    val verses: List<VerseTiming>,
)

/** `timing-<ID>.json`. */
class BookTiming(val id: String, val voice: String, val tracks: List<TrackTiming>) {
    companion object {
        fun parse(text: String): BookTiming {
            val root = dataJson.parseToJsonElement(text).jsonObject
            val tracks = root.getValue("tracks").jsonArray.map { element ->
                val track = element.jsonObject
                val verses = track.getValue("verses").jsonArray.map { verseElement ->
                    val v = verseElement.jsonArray
                    val times = v[3].jsonArray
                    // An odd count would make the last word's end unreadable; drop the stray value.
                    val count = times.size - times.size % 2
                    VerseTiming(
                        chapter = v[0].jsonPrimitive.int,
                        verse = v[1].jsonPrimitive.int,
                        startMs = v[2].jsonPrimitive.int,
                        wordTimes = IntArray(count) { times[it].jsonPrimitive.int },
                    )
                }
                TrackTiming(track.string("file"), track.getValue("ms").jsonPrimitive.int, verses)
            }
            return BookTiming(root.string("id"), root.string("voice"), tracks)
        }

        private fun JsonObject.string(key: String): String = getValue(key).jsonPrimitive.content
    }
}

/** Names a track: its book and its index in that book's tracks. */
data class TrackID(val book: String, val index: Int)

/** A track with its address. */
class VoiceTrack(val id: TrackID, val file: String, val durationMs: Int, val verses: List<VerseTiming>) {
    fun ref(verseIndex: Int): VerseRef = verses[verseIndex].let { VerseRef(id.book, it.chapter, it.verse) }
    val firstVerse: VerseRef? get() = if (verses.isEmpty()) null else ref(0)
    val lastVerse: VerseRef? get() = if (verses.isEmpty()) null else ref(verses.size - 1)
}

/** Where a verse is in the voice pack. */
data class VerseLocation(
    val track: TrackID,
    val file: String,
    val trackMs: Int,
    /** Where to seek to start the verse. */
    val startMs: Int,
    /** Index of the verse in the track's verses. */
    val verseIndex: Int,
)

/** What is being spoken at a moment of a track. */
data class SpokenPosition(val verse: VerseRef, val verseIndex: Int, val word: Int?)

/**
 * Reads timing files one book at a time on first use and keeps the few used most recently.
 * Safe to use from any thread; lookups are synchronous.
 */
class TimingStore(
    /** Book ids in listening (canonical) order. */
    val bookIDs: List<String>,
    /** The books that have a timing file. Listening is offered only for these. */
    val booksWithTiming: Set<String>,
    private val load: (String) -> String?,
) {
    private class LoadedBook(val timing: BookTiming, val slots: Map<VerseRef, Slot>)
    private class Slot(val track: Int, val verse: Int)

    private val positions: Map<String, Int> = bookIDs.withIndex().associate { it.value to it.index }
    private val cache = LinkedHashMap<String, LoadedBook>(8, 0.75f, true)
    private val pinned = HashSet<String>()

    /** In memory (tests). */
    constructor(bookIDs: List<String>, timings: List<BookTiming>) : this(
        bookIDs, timings.map { it.id }.filter { it in bookIDs }.toSet(), { null },
    ) {
        for (t in timings) if (t.id in bookIDs) {
            cache[t.id] = index(t)
            pinned += t.id
        }
    }

    /** True when at least one book can be listened to. */
    val isAvailable: Boolean get() = booksWithTiming.isNotEmpty()

    fun hasTiming(bookID: String): Boolean = bookID in booksWithTiming

    /** The next book after this one that has a timing file. */
    fun nextBookWithTiming(bookID: String): String? {
        val p = positions[bookID] ?: return null
        return bookIDs.drop(p + 1).firstOrNull { it in booksWithTiming }
    }

    fun isLastTrackOfBook(id: TrackID): Boolean {
        val count = book(id.book)?.timing?.tracks?.size ?: return false
        return id.index == count - 1
    }

    /** Loads a book now, so a later lookup on the main thread does not wait for it. */
    fun preload(bookID: String) {
        book(bookID)
    }

    private fun book(bookID: String): LoadedBook? {
        synchronized(cache) { cache[bookID]?.let { return it } }
        if (bookID !in booksWithTiming) return null
        val loaded = try {
            load(bookID)?.let { index(BookTiming.parse(it)) }
        } catch (_: Exception) {
            null
        } ?: return null
        synchronized(cache) {
            cache[bookID]?.let { return it }
            cache[bookID] = loaded
            // A session needs two books (the one heard and, near its end, the next); the third
            // is for a book being read meanwhile.
            val droppable = cache.keys.filter { it !in pinned }
            for (old in droppable.take((droppable.size - CACHED_BOOK_LIMIT).coerceAtLeast(0))) cache.remove(old)
        }
        return loaded
    }

    private fun index(timing: BookTiming): LoadedBook {
        val slots = HashMap<VerseRef, Slot>()
        timing.tracks.forEachIndexed { t, track ->
            track.verses.forEachIndexed { v, verse ->
                slots.getOrPut(VerseRef(timing.id, verse.chapter, verse.verse)) { Slot(t, v) }
            }
        }
        return LoadedBook(timing, slots)
    }

    // Tracks

    fun track(id: TrackID): VoiceTrack? {
        val t = book(id.book)?.timing?.tracks?.getOrNull(id.index) ?: return null
        return VoiceTrack(id, t.file, t.ms, t.verses)
    }

    /** The first track of the first book that has a voice. */
    val firstTrack: TrackID? get() = firstTrack(0, 1)

    /** The last track of the last book that has a voice. */
    val lastTrack: TrackID? get() = firstTrack(bookIDs.size - 1, -1)

    /** The track after this one, crossing into the next book with a voice. null after the last. */
    fun trackAfter(id: TrackID): TrackID? {
        val count = book(id.book)?.timing?.tracks?.size
        if (count != null && id.index + 1 < count) return TrackID(id.book, id.index + 1)
        val p = positions[id.book] ?: return null
        return firstTrack(p + 1, 1)
    }

    /** The track before this one, crossing into the previous book with a voice. */
    fun trackBefore(id: TrackID): TrackID? {
        val count = book(id.book)?.timing?.tracks?.size
        if (id.index > 0 && count != null && id.index - 1 < count) return TrackID(id.book, id.index - 1)
        val p = positions[id.book] ?: return null
        return firstTrack(p - 1, -1)
    }

    private fun firstTrack(start: Int, step: Int): TrackID? {
        var p = start
        while (p >= 0 && p < bookIDs.size) {
            val id = bookIDs[p]
            val count = if (id in booksWithTiming) book(id)?.timing?.tracks?.size ?: 0 else 0
            if (count > 0) return TrackID(id, if (step > 0) 0 else count - 1)
            p += step
        }
        return null
    }

    // Verses

    /** Where a verse is, or null when its book has no voice or the verse is not in it. */
    fun locate(ref: VerseRef): VerseLocation? {
        val book = book(ref.book) ?: return null
        val slot = book.slots[ref] ?: return null
        val track = book.timing.tracks[slot.track]
        return VerseLocation(TrackID(ref.book, slot.track), track.file, track.ms, track.verses[slot.verse].startMs, slot.verse)
    }

    fun timing(ref: VerseRef): VerseTiming? {
        val book = book(ref.book) ?: return null
        val slot = book.slots[ref] ?: return null
        return book.timing.tracks[slot.track].verses[slot.verse]
    }

    /** When word `word` (0-based) of a verse starts, in its track's time. */
    fun wordStartMs(ref: VerseRef, word: Int): Int? {
        val v = timing(ref) ?: return null
        return if (word >= 0 && word < v.wordCount) v.wordStartMs(word) else null
    }

    /**
     * What is spoken at `ms` in a track: the last word started. Through the silence that leads
     * into a verse the answer is still the verse before, on its last word, so the mark never
     * blinks off between verses. Before the first word of the track's first verse (the spoken
     * heading) it is that verse with no word. null only for an unknown or empty track.
     */
    fun position(id: TrackID, ms: Int): SpokenPosition? {
        val track = book(id.book)?.timing?.tracks?.getOrNull(id.index) ?: return null
        if (track.verses.isEmpty()) return null
        var low = 0
        var high = track.verses.size // first verse starting after ms
        while (low < high) {
            val mid = (low + high) / 2
            if (track.verses[mid].startMs <= ms) low = mid + 1 else high = mid
        }
        val index = (low - 1).coerceAtLeast(0)
        val verse = track.verses[index]
        val firstWord = if (verse.wordCount > 0) verse.wordStartMs(0) else verse.startMs
        if (index > 0 && ms < firstWord) {
            val previous = track.verses[index - 1]
            previous.wordAt(ms)?.let { word ->
                return SpokenPosition(VerseRef(id.book, previous.chapter, previous.verse), index - 1, word)
            }
        }
        return SpokenPosition(VerseRef(id.book, verse.chapter, verse.verse), index, verse.wordAt(ms))
    }

    /** The verse after this one in listening order, crossing tracks and books. */
    fun verseAfter(ref: VerseRef): VerseRef? {
        val loc = locate(ref) ?: return null
        val track = track(loc.track) ?: return null
        if (loc.verseIndex + 1 < track.verses.size) return track.ref(loc.verseIndex + 1)
        var next = trackAfter(loc.track)
        while (next != null) {
            track(next)?.firstVerse?.let { return it }
            next = trackAfter(next)
        }
        return null
    }

    /** The verse before this one in listening order. */
    fun verseBefore(ref: VerseRef): VerseRef? {
        val loc = locate(ref) ?: return null
        val track = track(loc.track) ?: return null
        if (loc.verseIndex > 0) return track.ref(loc.verseIndex - 1)
        var previous = trackBefore(loc.track)
        while (previous != null) {
            track(previous)?.lastVerse?.let { return it }
            previous = trackBefore(previous)
        }
        return null
    }

    /** The first verse, in listening order, of the chapter holding `ref`. */
    fun chapterStart(ref: VerseRef): VerseRef? {
        locate(ref) ?: return null
        var start = ref
        while (true) {
            val previous = verseBefore(start) ?: break
            if (previous.chapterRef != ref.chapterRef) break
            start = previous
        }
        return start
    }

    /** The first verse of the next chapter in listening order, or null in the last chapter. */
    fun nextChapterStart(ref: VerseRef): VerseRef? {
        var v = ref
        while (true) {
            val next = verseAfter(v) ?: return null
            if (next.chapterRef != ref.chapterRef) return next
            v = next
        }
    }

    /** The first verse of the chapter before the one holding `ref`. */
    fun previousChapterStart(ref: VerseRef): VerseRef? {
        val start = chapterStart(ref) ?: return null
        val previous = verseBefore(start) ?: return null
        return chapterStart(previous)
    }

    companion object {
        const val CACHED_BOOK_LIMIT = 3

        /** No voice at all. */
        val empty = TimingStore(emptyList(), emptyList<BookTiming>())

        /** The timing files beside a store's Bible data. `available` says which files exist. */
        fun of(store: BibleStore, available: (String) -> Boolean): TimingStore {
            val ids = store.books.map { it.id }
            return TimingStore(ids, ids.filter { available("timing-$it.json") }.toSet()) { bookID ->
                store.open("timing-$bookID.json")?.use { it.readBytes().decodeToString() }
            }
        }
    }
}
