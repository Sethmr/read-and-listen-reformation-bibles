package com.manugames.geneva.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * When a reading plan's daily reminder comes, and whether it is shown (docs/READING_PLANS.md,
 * "The optional daily reminder"). The Android side of the rules in Geneva/App/PlanReminders.swift,
 * kept apart from the alarm so it can be tested.
 */
object PlanReminderSchedule {
    /** 7:00 in the morning. */
    const val DEFAULT_MINUTES = 7 * 60

    /** A plan that is followed, not paused and not finished has a reminder; any other has none. */
    fun wanted(status: PlanStatus?): Boolean =
        status != null && status.enrollment.pausedAt == null && !status.isFinished && status.currentDay != null

    /** Whether the reader finished a reading of the plan on the day `now` falls on. */
    fun readOn(status: PlanStatus, now: Long, zone: ZoneId): Boolean {
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        return status.enrollment.marks.any { Instant.ofEpochMilli(it.date).atZone(zone).toLocalDate() == today }
    }

    /**
     * The next reminder after `now`, at `minutes` past midnight: today's if that time is still
     * ahead and nothing of the plan was read today, else tomorrow's. Built from the date and the
     * clock time, so a change to or from summer time keeps the hour the reader chose.
     */
    fun next(now: Long, minutes: Int, readToday: Boolean, zone: ZoneId): Long {
        val nowAt = Instant.ofEpochMilli(now).atZone(zone)
        fun on(date: LocalDate): ZonedDateTime = date.atStartOfDay(zone).withHour(minutes / 60).withMinute(minutes % 60)
        val today = on(nowAt.toLocalDate())
        val at = if (!readToday && today.isAfter(nowAt)) today else on(nowAt.toLocalDate().plusDays(1))
        return at.toInstant().toEpochMilli()
    }
}
