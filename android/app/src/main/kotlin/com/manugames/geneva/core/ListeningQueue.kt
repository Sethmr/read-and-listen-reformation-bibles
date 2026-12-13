package com.manugames.geneva.core

import kotlinx.serialization.Serializable

/**
 * Passages read aloud one after another: a reading plan's day ("Listen to these readings").
 * M'Cheyne's day of Genesis 1, Matthew 1, Ezra 1 and Acts 1 is four entries; the narration plays
 * each to its end and then goes to the start of the next, and the lock screen's next and previous
 * move between them. `ListeningModel` plays it; `AppModel` ticks each entry heard out in the plan
 * (docs/READING_PLANS.md, "Listening to a day").
 *
 * A port of GenevaCore/Sources/GenevaCore/ListeningQueue.swift (branch plans-12), with the same
 * field names, so the saved form is the same on both platforms. Saved with the listening place,
 * so play after a relaunch carries on through the same day.
 */
@Serializable
data class ListeningQueue(
    val plan: String,
    val day: Int,
    /** For the lock screen: "M'Cheyne's calendar, December 9". */
    val title: String = "",
    val entries: List<Entry>,
    /** The entry being heard. */
    val index: Int = 0,
) {
    /** One part of the day: a chapter, or verses of one chapter. */
    @Serializable
    data class Entry(
        /** The plan part's key: "GEN 1", "PSA 119:1-24". */
        val part: String,
        /** Where the part is in the plan's day, to tick it. */
        val reading: Int,
        val partIndex: Int,
        /** The first and last verse of the part as this edition numbers them. */
        val first: VerseRef,
        val last: VerseRef,
        /** For the lock screen: "Genesis 1", "Psalm 119:1–24". */
        val title: String,
        /** The whole chapter (no verses in the plan), not a portion of it. */
        val wholeChapter: Boolean,
    ) {
        val chapter: ChapterRef get() = first.chapterRef

        fun contains(ref: VerseRef): Boolean = ref.chapterRef == chapter && ref.verse >= first.verse && ref.verse <= last.verse
    }

    /** Whether this queue can be used (a saved one may be damaged). */
    val isValid: Boolean get() = entries.isNotEmpty()

    val current: Entry get() = entries[index.coerceIn(0, entries.size - 1)]
    val hasNext: Boolean get() = index + 1 < entries.size
    val hasPrevious: Boolean get() = index > 0

    /** The entry holding `ref`, the current one first. */
    fun entryIndex(ref: VerseRef): Int? {
        if (index in entries.indices && entries[index].contains(ref)) return index
        return entries.indexOfFirst { it.contains(ref) }.takeIf { it >= 0 }
    }

    /** The same queue standing on entry `i`. */
    fun at(i: Int): ListeningQueue = copy(index = i.coerceIn(0, maxOf(0, entries.size - 1)))

    companion object {
        /**
         * The day `day` of `plan` as a queue, from its first part. null for a day that is not in
         * the plan or has no part this edition's Bible holds.
         */
        fun of(plan: ReadingPlan, day: Int, title: String, store: BibleStore): ListeningQueue? {
            val readings = plan.day(day)?.readings ?: return null
            val entries = mutableListOf<Entry>()
            for ((r, reading) in readings.withIndex()) {
                for ((p, part) in reading.parts.withIndex()) {
                    if (store.book(part.book) == null) continue
                    val chapterFirst = store.firstVerse(part.chapterRef)
                    val chapterLast = store.lastVerse(part.chapterRef)
                    val verses = part.verses
                    val first = if (verses != null) VerseRef(part.book, part.chapter, verses.first) else chapterFirst
                    val last = if (verses != null) VerseRef(part.book, part.chapter, minOf(verses.last, chapterLast.verse)) else chapterLast
                    val partTitle = PlanReading(listOf(part)).format { store.book(it) }
                    entries += Entry(part.key, r, p, first, last, partTitle, wholeChapter = verses == null)
                }
            }
            if (entries.isEmpty()) return null
            return ListeningQueue(plan.id, day, title, entries)
        }
    }
}
