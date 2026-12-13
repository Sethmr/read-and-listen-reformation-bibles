package com.manugames.geneva.core

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

// What the "Today's reading" widget shows (docs/WIDGETS.md on the iOS branch `widgets`, and
// docs/ANDROID_PARITY.md). A port of GenevaCore's WidgetSnapshot.swift with the same fields, made
// from the model in the app's own process: Android widgets run inside the app, so nothing is
// written to a shared container and nothing leaves the device.

/** The reader's place, where listening stopped, and the reader's day in the first plan followed. */
@Serializable
data class WidgetSnapshot(
    /** "Geneva Bible, 1599". */
    val edition: String,
    /** The reader's theme, so the widget wears the app's colours. */
    val theme: Theme,
    /** The verse at the top of the page being read. */
    val place: WidgetPlace,
    /** Where listening stopped, when the reader has listened; null before the first time. */
    val listening: WidgetPlace? = null,
    /** The first plan followed (being read before paused or finished ones); null with none. */
    val plan: WidgetPlan? = null,
) {
    companion object {
        /** The longest excerpt kept, in characters; a widget shows less. */
        const val EXCERPT_LIMIT = 160

        /** The snapshot of `model` now. `dayTitle` names a plan day as the plans screen does. */
        fun of(model: AppModel, planName: (ReadingPlan) -> String, dayTitle: (ReadingPlan, Int) -> String): WidgetSnapshot {
            val store = model.store
            fun place(ref: VerseRef): WidgetPlace {
                val text = store.verse(ref)?.let { model.text(it) } ?: ""
                return WidgetPlace(ref, model.format(ref), model.format(ref.chapterRef), excerpt(text))
            }
            val followed = model.followedPlans
            // The plan a widget speaks of: the first one being read (not paused or finished), else
            // the first followed at all, so a paused plan still shows where it stands.
            val status = followed.firstOrNull { !it.enrollment.isPaused && !it.isFinished } ?: followed.firstOrNull()
            val plan = status?.let { s ->
                val day = s.currentDay
                val readings = day?.let { d ->
                    (s.plan.day(d)?.readings ?: emptyList()).mapIndexed { i, reading ->
                        WidgetReading(reading.format { store.book(it) }, reading.start, s.isDone(d, i))
                    }
                } ?: emptyList()
                WidgetPlan(
                    id = s.plan.id, name = planName(s.plan), dayTitle = day?.let { dayTitle(s.plan, it) } ?: "",
                    readings = readings, finishedReadings = s.finishedReadings, totalReadings = s.totalReadings,
                    isPaused = s.enrollment.isPaused, isFinished = s.isFinished,
                    lastRead = s.enrollment.marks.maxOfOrNull { it.date },
                )
            }
            return WidgetSnapshot(
                store.edition, model.settings.theme, place(model.position),
                model.listening.resumePoint?.let { place(it.verse) }, plan,
            )
        }

        /** The opening words of a verse, cut at a word boundary with an ellipsis when long. */
        fun excerpt(text: String, limit: Int = EXCERPT_LIMIT): String {
            val trimmed = text.trim()
            if (trimmed.length <= limit) return trimmed
            val cut = trimmed.take(limit)
            val words = cut.lastIndexOf(' ').takeIf { it > 0 }?.let { cut.take(it) } ?: cut
            return words.trimEnd { it.isWhitespace() || !it.isLetterOrDigit() } + "…"
        }
    }
}

@Serializable
data class WidgetPlace(
    val ref: VerseRef,
    /** "Psalm 23:1". */
    val title: String,
    /** "Psalm 23". */
    val chapterTitle: String,
    /** The verse's opening words in the reader's spelling, cut short. */
    val excerpt: String,
)

@Serializable
data class WidgetPlan(
    val id: String,
    /** "M'Cheyne's calendar". */
    val name: String,
    /** "Day 42", or for M'Cheyne's calendar the date: "December 9". */
    val dayTitle: String,
    val readings: List<WidgetReading>,
    val finishedReadings: Int,
    val totalReadings: Int,
    val isPaused: Boolean = false,
    val isFinished: Boolean = false,
    /** When the reader last finished a reading of this plan (ms since 1970). */
    val lastRead: Long? = null,
) {
    /** The first reading of the day not yet done; null when the day (or the plan) is done. */
    val next: WidgetReading? get() = readings.firstOrNull { !it.done }

    /** Whether a reading of this plan was finished on the day of `now`. */
    fun readOn(now: Long, zone: ZoneId): Boolean {
        val last = lastRead ?: return false
        return Instant.ofEpochMilli(last).atZone(zone).toLocalDate() == Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    }
}

/** One reading of the day: "Genesis 1–2". */
@Serializable
data class WidgetReading(val title: String, val start: VerseRef, val done: Boolean)

/**
 * What one widget draws from a snapshot at a moment: the iOS widget's `ReadingContent`. The words
 * that are not the reader's own come in from the app's resources.
 */
class WidgetContent(val snapshot: WidgetSnapshot, now: Long, zone: ZoneId, words: Words, scheme: String) {
    data class Words(val todaysReading: String, val readToday: String, val reading: String, val listen: String, val carryOn: String)

    private val plan = snapshot.plan
    private val due: WidgetReading? = plan?.takeIf { !it.isPaused }?.next

    /** "Today's reading", "Read today", or "Reading". */
    val label: String = when {
        due != null -> words.todaysReading
        plan != null && !plan.isPaused && !plan.isFinished && plan.readOn(now, zone) -> words.readToday
        else -> words.reading
    }

    /** "Revelation 9", or "Psalm 23". */
    val title: String = due?.title ?: snapshot.place.chapterTitle

    /** "December 9 · M'Cheyne's calendar", or the verse's opening words. */
    val subtitle: String = if (plan != null && due != null) "${plan.dayTitle} · ${plan.name}" else snapshot.place.excerpt

    /** The reading or verse opened by a tap. */
    val openLink: String = AppLink.Read(due?.start ?: snapshot.place.ref).url(scheme)

    /** Listen to the reading, or carry on where listening stopped. */
    val listenLink: String = AppLink.Listen(due?.start).url(scheme)

    val listenLabel: String = if (due == null && snapshot.listening != null) words.carryOn else words.listen

    /** The day's readings with their ticks, when a plan is being read. */
    val readings: List<WidgetReading> = if (due != null) plan?.readings ?: emptyList() else emptyList()
}
