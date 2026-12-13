package com.manugames.geneva.core

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * The study reminder (docs/STUDY_REMINDER.md): a notice at a time of day the reader chose, every
 * day or on chosen weekdays. Off unless turned on in Reading settings. Kept apart from the alarm
 * so the rules can be tested; the Android side is StudyReminders.kt.
 */
data class StudyReminderSettings(
    /** Minutes after midnight, local time. */
    val minutes: Int = StudyReminderSchedule.DEFAULT_MINUTES,
    /** Never empty: the page does not let the last day be turned off. */
    val days: Set<DayOfWeek> = DayOfWeek.entries.toSet(),
) {
    val everyDay: Boolean get() = days.size == 7

    /** The days as seven bits, Monday the lowest, for the preferences file. */
    val dayBits: Int get() = days.fold(0) { bits, day -> bits or (1 shl (day.value - 1)) }

    companion object {
        fun daysOf(bits: Int): Set<DayOfWeek> = DayOfWeek.entries.filter { bits and (1 shl (it.value - 1)) != 0 }.toSet()
    }
}

object StudyReminderSchedule {
    /** 7:00 in the morning, the same as a plan's reminder. */
    const val DEFAULT_MINUTES = 7 * 60

    /**
     * An alarm that comes later than this after the chosen time is not shown (only the next is
     * set). An inexact alarm may come up to about an hour late; one that comes much later was set
     * before a change of clock or time zone, or held back while the phone was off, and a notice
     * at the wrong hour is worse than none.
     */
    const val LATEST_MS = 3 * 60 * 60 * 1000L

    private fun at(date: LocalDate, minutes: Int, zone: ZoneId): ZonedDateTime =
        date.atStartOfDay(zone).withHour(minutes / 60).withMinute(minutes % 60)

    /**
     * The next reminder after `now`: the first chosen day, from today, whose time is still ahead.
     * With `skipToday` (the reader has read today, or the app has already reminded today) today
     * is passed over. Built from the date and the clock time, so a change to or from summer time,
     * or a new time zone once the alarms are set again, keeps the hour the reader chose. null when
     * no day is chosen.
     */
    fun next(now: Long, settings: StudyReminderSettings, skipToday: Boolean, zone: ZoneId): Long? {
        if (settings.days.isEmpty()) return null
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        val today = nowAt.toLocalDate()
        for (offset in 0L..7L) {
            if (offset == 0L && skipToday) continue
            val date = today.plusDays(offset)
            if (date.dayOfWeek !in settings.days) continue
            val time = at(date, settings.minutes, zone)
            if (time.isAfter(nowAt)) return time.toInstant().toEpochMilli()
        }
        return null
    }

    /** Whether an alarm going off at `now` is today's reminder: a chosen day, at or after its time, not long after. */
    fun due(now: Long, settings: StudyReminderSettings, zone: ZoneId): Boolean {
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        if (nowAt.dayOfWeek !in settings.days) return false
        val time = at(nowAt.toLocalDate(), settings.minutes, zone).toInstant().toEpochMilli()
        return now >= time && now - time < LATEST_MS
    }
}

/**
 * How the study reminder and the plans' reminders combine (docs/STUDY_REMINDER.md; the same rule as
 * iOS's `ReminderSchedule`, docs/REMINDERS.md): the reader is never reminded twice in a day.
 *
 * 1. On a day the study reminder covers (on, and that weekday chosen) it is that day's only notice;
 *    the plans' reminders do not come, and the study reminder names today's plan reading instead.
 * 2. On the other days each plan with a reminder gets its own, as before.
 * 3. None today once the reader has finished a plan reading today (the study reminder: any plan;
 *    a plan's reminder: that plan).
 */
object ReminderDay {
    /** Whether the study reminder covers `date`: it is on and that weekday is chosen. */
    fun covers(study: StudyReminderSettings?, date: LocalDate): Boolean = study != null && date.dayOfWeek in study.days

    /** Whether the reader finished a reading of any of these plans on the day `now` falls on. */
    fun planReadOn(now: Long, plans: List<PlanStatus>, zone: ZoneId): Boolean {
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        return plans.any { status -> status.enrollment.marks.any { Instant.ofEpochMilli(it.date).atZone(zone).toLocalDate() == today } }
    }

    /**
     * A plan's next reminder at `minutes` past midnight: the first day from today whose time is
     * still ahead, not passed over (`readToday`), and not covered by the study reminder. null when
     * the study reminder covers every day.
     */
    fun nextPlanReminder(now: Long, minutes: Int, readToday: Boolean, study: StudyReminderSettings?, zone: ZoneId): Long? {
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        for (offset in 0L..7L) {
            if (offset == 0L && readToday) continue
            val date = nowAt.toLocalDate().plusDays(offset)
            if (covers(study, date)) continue
            val at = date.atStartOfDay(zone).withHour(minutes / 60).withMinute(minutes % 60)
            if (at.isAfter(nowAt)) return at.toInstant().toEpochMilli()
        }
        return null
    }
}
