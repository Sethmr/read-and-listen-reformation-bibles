package com.manugames.geneva.core

import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull

// What a reader has done in their reading plans: progress is the readings finished, never the
// calendar; a chapter finished by reading or by listening counts the same; a plan can be paused,
// restarted or dropped. Saved in `save/plan-progress.json`, apart from every existing file (and
// so inside the folder Android's backup already takes). A port of
// GenevaCore/Sources/GenevaCore/PlanProgress.swift. Times are milliseconds since 1970.

/** One piece of a plan finished (or, in `cleared`, taken back): the part's key, which time it comes in the plan (from 1), when. */
@Serializable
data class PlanMark(val part: String, val n: Int, val date: Long) {
    val slot: PlanSlot get() = PlanSlot(part, n)
}

/** A part's place in a plan: what a mark marks. */
data class PlanSlot(val part: String, val n: Int) : Comparable<PlanSlot> {
    override fun compareTo(other: PlanSlot): Int = compareValuesBy(this, other, { it.part }, { it.n })
}

/** One plan the reader is following. `started` names the run: a restart is a new run. */
@Serializable
data class PlanEnrollment(
    val plan: String,
    val revision: String,
    val started: Long,
    /** The day the run began on (1-based); the days go round from here. */
    val firstDay: Int = 1,
    /** The time the calendar counts from: `started`, moved later by the time spent paused. */
    val scheduleFrom: Long = started,
    val pausedAt: Long? = null,
    /** The last change of the first day, the pause or the revision (to merge two copies). */
    val stateChanged: Long = started,
    /** Finished, in slot order, one per slot. */
    val marks: List<PlanMark> = emptyList(),
    /** Ticked and taken back, in slot order, one per slot. */
    val cleared: List<PlanMark> = emptyList(),
) {
    val isPaused: Boolean get() = pausedAt != null
    val done: Set<PlanSlot> get() = marks.map { it.slot }.toSet()

    fun mark(slots: List<PlanSlot>, date: Long): PlanEnrollment {
        if (slots.isEmpty()) return this
        val new = slots.toSet()
        return copy(
            marks = (marks.filter { it.slot !in new } + slots.map { PlanMark(it.part, it.n, date) }).sortedBy { it.slot },
            cleared = cleared.filter { it.slot !in new },
        )
    }

    fun clear(slots: List<PlanSlot>, date: Long): PlanEnrollment {
        val gone = slots.toSet().intersect(done)
        if (gone.isEmpty()) return this
        var kept = (cleared.filter { it.slot !in gone } + gone.map { PlanMark(it.part, it.n, date) }).sortedBy { it.slot }
        if (kept.size > PlanProgress.CLEARED_LIMIT) {
            kept = kept.sortedByDescending { it.date }.take(PlanProgress.CLEARED_LIMIT).sortedBy { it.slot }
        }
        return copy(marks = marks.filter { it.slot !in gone }, cleared = kept)
    }
}

@Serializable
data class PlanDrop(val plan: String, val date: Long)

/** Everything the reader has done in reading plans. An immutable value: every change returns a new one. */
@Serializable
data class PlanProgress(
    val schemaVersion: Int = CURRENT_SCHEMA_VERSION,
    /** In the order started. */
    val enrollments: List<PlanEnrollment> = emptyList(),
    /** The latest drop of each plan. */
    val drops: List<PlanDrop> = emptyList(),
) {
    fun enrollment(planID: String): PlanEnrollment? = enrollments.firstOrNull { it.plan == planID }

    fun status(plan: ReadingPlan): PlanStatus? = enrollment(plan.id)?.let { PlanStatus(plan, it) }

    /** Begins `plan` at `firstDay`. A plan already followed begins again (a restart). */
    fun start(plan: ReadingPlan, firstDay: Int = 1, date: Long): PlanProgress {
        val day = if (firstDay in 1..maxOf(1, plan.dayCount)) firstDay else 1
        val run = PlanEnrollment(plan.id, plan.revision, date, day)
        val i = enrollments.indexOfFirst { it.plan == plan.id }
        return copy(enrollments = if (i >= 0) enrollments.toMutableList().also { it[i] = run } else enrollments + run)
    }

    fun restart(plan: ReadingPlan, firstDay: Int? = null, date: Long): PlanProgress =
        start(plan, firstDay ?: enrollment(plan.id)?.firstDay ?: 1, date)

    fun drop(planID: String, date: Long): PlanProgress {
        if (enrollment(planID) == null) return this
        return copy(enrollments = enrollments.filter { it.plan != planID }, drops = drops.filter { it.plan != planID } + PlanDrop(planID, date))
    }

    /** While paused a plan takes no automatic ticks and its calendar stands still. */
    fun pause(planID: String, date: Long): PlanProgress = update(planID) {
        if (it.pausedAt != null) it else it.copy(pausedAt = date, stateChanged = date)
    }

    fun resume(planID: String, date: Long): PlanProgress = update(planID) {
        val pausedAt = it.pausedAt ?: return@update it
        it.copy(scheduleFrom = it.scheduleFrom + maxOf(0, date - pausedAt), pausedAt = null, stateChanged = date)
    }

    private fun update(planID: String, change: (PlanEnrollment) -> PlanEnrollment): PlanProgress =
        copy(enrollments = enrollments.map { if (it.plan == planID) change(it) else it })

    /** A reading ticked or unticked by hand, on any day, paused or not. */
    fun setReading(done: Boolean, plan: ReadingPlan, day: Int, reading: Int, date: Long): PlanProgress {
        val slots = status(plan)?.slots(day, reading) ?: return this
        return update(plan.id) { if (done) it.mark(slots, date) else it.clear(slots, date) }
    }

    /**
     * Ticks one part of a reading that the narration of the day played to its end
     * (`ListeningQueue`). `key` is the part as the queue named it: a plan rebuilt since, with
     * another part there, ticks nothing. Like every automatic tick, nothing while paused.
     * Returns the progress unchanged when it ticked nothing.
     */
    fun partHeard(plan: ReadingPlan, day: Int, reading: Int, part: Int, key: String, date: Long): PlanProgress {
        val status = status(plan) ?: return this
        if (status.enrollment.isPaused) return this
        if (plan.day(day)?.readings?.getOrNull(reading)?.parts?.getOrNull(part)?.key != key) return this
        val slot = status.slots(day, reading)?.getOrNull(part) ?: return this
        if (slot in status.enrollment.done) return this
        return update(plan.id) { it.mark(listOf(slot), date) }
    }

    fun setDay(done: Boolean, plan: ReadingPlan, day: Int, date: Long): PlanProgress {
        val readings = plan.day(day)?.readings?.indices ?: return this
        return readings.fold(this) { p, r -> p.setReading(done, plan, day, r, date) }
    }

    /**
     * The reader finished `chapter` by reading or listening (or read it up to `throughVerse`).
     * Ticks the matching parts in every plan followed and not paused: first in the reader's day
     * and the LOOK_AHEAD days from it, else in a day left open behind it; each part once.
     * Returns the new progress and the plans that changed.
     */
    fun chapterFinished(chapter: ChapterRef, throughVerse: Int? = null, plans: List<ReadingPlan>, date: Long): Pair<PlanProgress, List<String>> {
        var progress = this
        val changed = mutableListOf<String>()
        for (plan in plans) {
            val run = progress.enrollment(plan.id) ?: continue
            if (run.isPaused) continue
            val slots = PlanStatus(plan, run).slotsFinishedBy(chapter, throughVerse)
            if (slots.isEmpty()) continue
            progress = progress.update(plan.id) { it.mark(slots, date) }
            changed += plan.id
        }
        return progress to changed
    }

    /**
     * Folds another copy into this one (for the later backup step): for each plan the later run
     * wins; two copies of one run keep every tick, a tick and its taking-back are settled by date
     * (a tick wins a tie), and the pause and first day come from the copy changed last. A drop
     * removes a run that began before it. Gives the same result whichever way round.
     */
    fun merge(other: PlanProgress): PlanProgress {
        val latestDrop = mutableMapOf<String, Long>()
        for (d in drops + other.drops) latestDrop[d.plan] = maxOf(latestDrop[d.plan] ?: Long.MIN_VALUE, d.date)
        val all = enrollments + other.enrollments
        val merged = all.map { it.plan }.distinct().mapNotNull { planID ->
            val runs = all.filter { it.plan == planID }
            val latest = runs.maxOf { it.started }
            val same = runs.filter { it.started == latest }
            val run = same.drop(1).fold(same[0]) { a, b -> combine(a, b) }
            val dropped = latestDrop[planID]
            if (dropped != null && dropped >= run.started) null
            else run.copy(marks = run.marks.sortedBy { it.slot }, cleared = run.cleared.sortedBy { it.slot })
        }
        return copy(
            enrollments = merged.sortedWith(compareBy({ it.started }, { it.plan })),
            drops = latestDrop.map { PlanDrop(it.key, it.value) }.sortedBy { it.plan },
        )
    }

    fun save(files: SaveFiles): Boolean = files.save(FILE_NAME, this)

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1
        const val FILE_NAME = "plan-progress.json"
        const val LOOK_AHEAD = 7
        const val CLEARED_LIMIT = 2000

        private val stateOrder = compareBy<PlanEnrollment>({ it.stateChanged }, { it.firstDay }, { it.pausedAt ?: -1 }, { it.revision })

        internal fun combine(a: PlanEnrollment, b: PlanEnrollment): PlanEnrollment {
            val state = if (stateOrder.compare(a, b) >= 0) a else b
            val events = mutableMapOf<PlanSlot, Pair<Long, Boolean>>()
            val all = a.marks.map { it to true } + b.marks.map { it to true } + a.cleared.map { it to false } + b.cleared.map { it to false }
            for ((mark, done) in all) {
                val held = events[mark.slot]
                if (held == null || mark.date > held.first || (mark.date == held.first && done && !held.second)) {
                    events[mark.slot] = mark.date to done
                }
            }
            val marks = events.filter { it.value.second }.map { PlanMark(it.key.part, it.key.n, it.value.first) }
            val cleared = events.filter { !it.value.second }.map { PlanMark(it.key.part, it.key.n, it.value.first) }
                .sortedByDescending { it.date }.take(CLEARED_LIMIT)
            return state.copy(marks = marks.sortedBy { it.slot }, cleared = cleared.sortedBy { it.slot })
        }

        /**
         * Reads `plan-progress.json`. Missing: no plans. Unreadable or of a newer schema: copied
         * aside (`.unreadable`) as SaveFiles does, and no plans. One damaged entry costs only that entry.
         */
        fun load(files: SaveFiles): PlanProgress {
            val file = files.file(FILE_NAME) ?: return PlanProgress()
            if (!file.isFile) return PlanProgress()
            val decoded = runCatching { decode(file.readText()) }.getOrNull()
            if (decoded == null) runCatching { file.copyTo(File(file.path + ".unreadable"), overwrite = true) }
            return decoded ?: PlanProgress()
        }

        /** Null when the text is not a progress file this version can read. */
        fun decode(text: String): PlanProgress? {
            val root = Json.parseToJsonElement(text) as? JsonObject ?: return null
            val version = (root["schemaVersion"] as? JsonPrimitive)?.intOrNull ?: return null
            if (version > CURRENT_SCHEMA_VERSION) return null
            val runs = mutableListOf<PlanEnrollment>()
            for (element in root["enrollments"] as? JsonArray ?: JsonArray(emptyList())) {
                val run = enrollment(element) ?: continue
                if (runs.none { it.plan == run.plan }) runs += run
            }
            val drops = (root["drops"] as? JsonArray)?.mapNotNull { e ->
                val o = e as? JsonObject ?: return@mapNotNull null
                val plan = o.string("plan") ?: return@mapNotNull null
                val date = o.long("date") ?: return@mapNotNull null
                PlanDrop(plan, date)
            } ?: emptyList()
            return PlanProgress(maxOf(version, CURRENT_SCHEMA_VERSION), runs, drops)
        }

        private fun enrollment(element: JsonElement): PlanEnrollment? {
            val o = element as? JsonObject ?: return null
            val plan = o.string("plan") ?: return null
            val started = o.long("started") ?: return null
            fun marks(key: String): List<PlanMark> {
                val seen = mutableSetOf<PlanSlot>()
                return (o[key] as? JsonArray)?.mapNotNull { e ->
                    val m = e as? JsonObject ?: return@mapNotNull null
                    val part = m.string("part") ?: return@mapNotNull null
                    val n = (m["n"] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
                    val date = m.long("date") ?: return@mapNotNull null
                    if (n > 0 && seen.add(PlanSlot(part, n))) PlanMark(part, n, date) else null
                }?.sortedBy { it.slot } ?: emptyList()
            }
            val marks = marks("marks")
            val ticked = marks.map { it.slot }.toSet()
            return PlanEnrollment(
                plan = plan,
                revision = o.string("revision") ?: "",
                started = started,
                firstDay = maxOf(1, (o["firstDay"] as? JsonPrimitive)?.intOrNull ?: 1),
                scheduleFrom = o.long("scheduleFrom") ?: started,
                pausedAt = o.long("pausedAt"),
                stateChanged = o.long("stateChanged") ?: started,
                marks = marks,
                cleared = marks("cleared").filter { it.slot !in ticked },
            )
        }

        private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
        private fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.takeIf { !it.isString }?.longOrNull

        /** For tests: the JSON a save writes. */
        internal fun encode(progress: PlanProgress): String = Json { encodeDefaults = true }.encodeToString(progress)
    }
}

/** A plan and the reader's run of it, read together: what is done, where the reader is. */
class PlanStatus(val plan: ReadingPlan, val enrollment: PlanEnrollment) {
    private val slotsByDay: List<List<List<PlanSlot>>>
    private val done: Set<PlanSlot> = enrollment.done

    init {
        val count = mutableMapOf<String, Int>()
        slotsByDay = plan.days.map { day ->
            day.readings.map { reading ->
                reading.parts.map { part ->
                    val n = (count[part.key] ?: 0) + 1
                    count[part.key] = n
                    PlanSlot(part.key, n)
                }
            }
        }
    }

    val dayCount: Int get() = plan.dayCount
    private val firstDay: Int get() = enrollment.firstDay.coerceIn(1, maxOf(1, dayCount))

    internal fun slots(day: Int, reading: Int): List<PlanSlot>? = slotsByDay.getOrNull(day - 1)?.getOrNull(reading)

    fun isDone(day: Int, reading: Int): Boolean = slots(day, reading)?.all { it in done } ?: false
    fun isDone(day: Int, reading: Int, part: Int): Boolean = slots(day, reading)?.getOrNull(part)?.let { it in done } ?: false
    fun isDone(day: Int): Boolean = slotsByDay.getOrNull(day - 1)?.all { r -> r.all { it in done } } ?: false
    fun isStarted(day: Int): Boolean = slotsByDay.getOrNull(day - 1)?.any { r -> r.any { it in done } } ?: false

    val totalReadings: Int get() = slotsByDay.sumOf { it.size }
    val finishedReadings: Int get() = slotsByDay.sumOf { d -> d.count { r -> r.all { it in done } } }
    val finishedDays: Int get() = (1..dayCount).count { isDone(it) }
    val fraction: Double get() = if (totalReadings == 0) 0.0 else finishedReadings.toDouble() / totalReadings
    val isFinished: Boolean get() = dayCount > 0 && finishedReadings == totalReadings
    val finishedOn: Long? get() = if (isFinished) enrollment.marks.maxOfOrNull { it.date } else null

    /** The days in the order this run reads them: from `firstDay` to the end, then from day 1. */
    val runOrder: List<Int> get() = if (dayCount == 0) emptyList() else (firstDay..dayCount) + (1 until firstDay)

    fun position(day: Int): Int = if (dayCount == 0) 0 else (day - firstDay + dayCount) % dayCount + 1
    private fun dayAt(position: Int): Int = (firstDay - 1 + position - 1) % dayCount + 1

    /** The earliest day of the run with something left. Null when finished. */
    val firstOpenDay: Int? get() = runOrder.firstOrNull { !isDone(it) }

    /**
     * The reader's day (the "today" marker): the first day with something left at or after the
     * furthest day they ticked anything in. Not the calendar; a day left open behind does not hold
     * it back. Null when finished.
     */
    val currentDay: Int?
        get() {
            if (dayCount == 0) return null
            val furthest = runOrder.indexOfLast { isStarted(it) }.let { if (it < 0) 1 else it + 1 }
            for (p in furthest..dayCount) if (!isDone(dayAt(p))) return dayAt(p)
            return firstOpenDay
        }

    /** Days before the reader's day with something left, in run order. */
    val openDaysBehind: List<Int>
        get() {
            val current = currentDay ?: return emptyList()
            return runOrder.take(position(current) - 1).filter { !isDone(it) }
        }

    /** The day the calendar has reached since the run began (paused time does not count). For a gentle "ahead" only. */
    fun calendarDay(now: Long, zone: ZoneId): Int? {
        if (dayCount == 0) return null
        val until = enrollment.pausedAt?.let { minOf(it, now) } ?: now
        val from = Instant.ofEpochMilli(enrollment.scheduleFrom).atZone(zone).toLocalDate()
        val to = Instant.ofEpochMilli(until).atZone(zone).toLocalDate()
        val elapsed = ChronoUnit.DAYS.between(from, to).toInt()
        return dayAt(elapsed.coerceIn(0, dayCount - 1) + 1)
    }

    /** Days ahead of the calendar: 0 when on or behind it (never shown as behind). */
    fun daysAhead(now: Long, zone: ZoneId): Int {
        val today = calendarDay(now, zone) ?: return 0
        val reached = currentDay?.let { position(it) - 1 } ?: dayCount
        return maxOf(0, reached - position(today))
    }

    internal fun slotsFinishedBy(chapter: ChapterRef, throughVerse: Int?): List<PlanSlot> {
        val current = currentDay ?: return emptyList()
        val start = position(current)
        val ahead = (start..minOf(dayCount, start + PlanProgress.LOOK_AHEAD - 1)).map { dayAt(it) }
        val behind = runOrder.take(start - 1)
        val chosen = mutableMapOf<String, PlanSlot>()
        for (days in listOf(ahead, behind)) {
            for (d in days) {
                plan.days[d - 1].readings.forEachIndexed { r, reading ->
                    reading.parts.forEachIndexed { p, part ->
                        if (part.key !in chosen) {
                            val slot = slotsByDay[d - 1][r][p]
                            if (slot !in done && part.isFinishedBy(chapter, throughVerse)) chosen[part.key] = slot
                        }
                    }
                }
            }
        }
        return chosen.values.sorted()
    }
}
