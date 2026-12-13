package com.manugames.geneva.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.Serializable

/**
 * What the rating prompt remembers between launches. Saved in the reading-state file on the
 * device (`state.json`) and nowhere else: never in the library. A port of GenevaCore's
 * RatingRecord (docs/SPEC.md, "Asking for a rating").
 */
@Serializable
data class RatingRecord(
    /** When the app was first brought to the front with this record (ms since 1970). */
    val firstUse: Long? = null,
    /** The chapters finished since the prompt was last asked for, each once, oldest first. */
    val finished: List<ChapterRef> = emptyList(),
    /** The app version the prompt was last asked for in ("1.0.2"). */
    val askedVersion: String? = null,
    val askedOn: Long? = null,
)

/**
 * Decides when the app may ask for a rating with the store's own card. Dates and chapters go in
 * and a yes or a no comes out; it reads no clock and touches no file. A port of GenevaCore's
 * RatingGate with the same rule and the same numbers:
 * - Never in the first visit, and never in a visit that began on the day of the first use.
 * - Only after `CHAPTERS_NEEDED` different chapters were finished: read to the end by turning the
 *   page into the next chapter after at least `MINIMUM_READING_MS` in it, or heard to the end by
 *   the narration running on into the next.
 * - Once for an app version, and never within `DAYS_BETWEEN_ASKS` days of the last time.
 * A visit runs from the app coming to the front until it has been away for `SAME_VISIT_GAP_MS`.
 */
class RatingGate(record: RatingRecord = RatingRecord()) {
    var record: RatingRecord = record.copy(finished = record.finished.take(CHAPTERS_NEEDED))
        private set

    /** When the visit now open began; null when none is open. */
    var visitBegan: Long? = null
        private set
    private var leftAt: Long? = null

    /** The app came to the front (a launch, or a return from the background). */
    fun cameToFront(now: Long) {
        if (record.firstUse == null) record = record.copy(firstUse = now)
        val left = leftAt
        leftAt = null
        // Never away, or back within the gap: the same visit. A clock set back reads as back at once.
        if (visitBegan != null && (left == null || now - left < SAME_VISIT_GAP_MS)) return
        visitBegan = now
    }

    /** The app went to the background. */
    fun wentAway(now: Long) {
        if (visitBegan == null) return
        leftAt = now
    }

    /** The page was turned by hand from `chapter` into the chapter after it, `openForMs` after it
     *  was opened. Returns true when that counts as reading the chapter to its end. */
    fun chapterRead(chapter: ChapterRef, openForMs: Long): Boolean {
        if (visitBegan == null || openForMs < MINIMUM_READING_MS) return false
        finish(chapter)
        return true
    }

    /** The narration played to the end of `chapter` and on into the next. */
    fun chapterHeard(chapter: ChapterRef) {
        if (visitBegan == null) return
        finish(chapter)
    }

    private fun finish(chapter: ChapterRef) {
        if (record.finished.size >= CHAPTERS_NEEDED || chapter in record.finished) return
        record = record.copy(finished = record.finished + chapter)
    }

    /** Whether the prompt may be asked for now. The caller still has to pick a calm moment. */
    fun mayAsk(version: String, now: Long, zone: ZoneId): Boolean {
        val firstUse = record.firstUse ?: return false
        val began = visitBegan ?: return false
        if (record.finished.size < CHAPTERS_NEEDED || record.askedVersion == version) return false
        if (day(began, zone) <= day(firstUse, zone)) return false
        val askedOn = record.askedOn
        if (askedOn != null && ChronoUnit.DAYS.between(day(askedOn, zone), day(now, zone)) < DAYS_BETWEEN_ASKS) return false
        return true
    }

    /** The prompt was asked for. Whether the store showed it is its own decision and the app is
     *  not told; either way this version does not ask again, and the next asks only after
     *  `CHAPTERS_NEEDED` more chapters. */
    fun asked(version: String, now: Long) {
        record = record.copy(askedVersion = version, askedOn = now, finished = emptyList())
    }

    private fun day(ms: Long, zone: ZoneId): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()

    companion object {
        /** One chapter may be a first look; three, with a return on another day, is a reader. */
        const val CHAPTERS_NEEDED = 3
        /** Leafing through to find a place is not reading. */
        const val MINIMUM_READING_MS = 10_000L
        /** The store shows its card only a few times a year; this spreads those out. */
        const val DAYS_BETWEEN_ASKS = 120L
        const val SAME_VISIT_GAP_MS = 30 * 60 * 1000L
    }
}
