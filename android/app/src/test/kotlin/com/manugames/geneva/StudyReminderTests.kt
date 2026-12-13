package com.manugames.geneva

import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanProgress
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.ReadingPlan
import com.manugames.geneva.core.ReminderDay
import com.manugames.geneva.core.StudyReminderSchedule
import com.manugames.geneva.core.StudyReminderSettings
import java.time.DayOfWeek
import java.time.DayOfWeek.FRIDAY
import java.time.DayOfWeek.MONDAY
import java.time.DayOfWeek.SATURDAY
import java.time.DayOfWeek.SUNDAY
import java.time.DayOfWeek.WEDNESDAY
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The study reminder's days and times, and how it combines with the plans' reminders (as iOS's ReminderSchedule). */
class StudyReminderTests {
    private val utc = ZoneOffset.UTC
    private val newYork = ZoneId.of("America/New_York")
    private val tokyo = ZoneId.of("Asia/Tokyo")
    private fun at(zone: ZoneId, y: Int, m: Int, d: Int, h: Int, min: Int = 0): Long =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toInstant().toEpochMilli()
    // 1 March 2027 is a Monday.
    private val everyDay = StudyReminderSettings(minutes = 20 * 60)
    private val weekends = StudyReminderSettings(minutes = 8 * 60 + 30, days = setOf(SATURDAY, SUNDAY))

    @Test fun everyDayItComesTodayWhileTheTimeIsAheadElseTomorrow() {
        assertEquals(at(utc, 2027, 3, 1, 20), StudyReminderSchedule.next(at(utc, 2027, 3, 1, 19), everyDay, false, utc))
        assertEquals(at(utc, 2027, 3, 2, 20), StudyReminderSchedule.next(at(utc, 2027, 3, 1, 20), everyDay, false, utc))
    }

    @Test fun chosenDaysSkipTheOthers() {
        // Monday morning: the next is Saturday 6 March at 8:30.
        assertEquals(at(utc, 2027, 3, 6, 8, 30), StudyReminderSchedule.next(at(utc, 2027, 3, 1, 7), weekends, false, utc))
        // Saturday after 8:30: Sunday.
        assertEquals(at(utc, 2027, 3, 7, 8, 30), StudyReminderSchedule.next(at(utc, 2027, 3, 6, 9), weekends, false, utc))
        // Sunday after 8:30: the next Saturday, six days on.
        assertEquals(at(utc, 2027, 3, 13, 8, 30), StudyReminderSchedule.next(at(utc, 2027, 3, 7, 9), weekends, false, utc))
    }

    @Test fun oneChosenDayComesAWeekLaterOnceItsTimeHasPassed() {
        val wednesdays = StudyReminderSettings(minutes = 6 * 60, days = setOf(WEDNESDAY))
        assertEquals(at(utc, 2027, 3, 10, 6), StudyReminderSchedule.next(at(utc, 2027, 3, 3, 6, 1), wednesdays, false, utc))
    }

    @Test fun aDayAlreadyReadOrRemindedIsPassedOver() {
        assertEquals(at(utc, 2027, 3, 2, 20), StudyReminderSchedule.next(at(utc, 2027, 3, 1, 9), everyDay, true, utc))
        assertEquals(at(utc, 2027, 3, 7, 8, 30), StudyReminderSchedule.next(at(utc, 2027, 3, 6, 7), weekends, true, utc))
    }

    @Test fun noDayChosenMeansNoReminder() {
        assertNull(StudyReminderSchedule.next(at(utc, 2027, 3, 1, 9), StudyReminderSettings(days = emptySet()), false, utc))
    }

    @Test fun summerTimeKeepsTheChosenHour() {
        // Clocks go forward in New York on Sunday 14 March 2027, back on Sunday 7 November.
        val sundays = StudyReminderSettings(minutes = 7 * 60, days = setOf(SUNDAY))
        assertEquals(at(newYork, 2027, 3, 14, 7), StudyReminderSchedule.next(at(newYork, 2027, 3, 13, 8), sundays, false, newYork))
        assertEquals(at(newYork, 2027, 11, 7, 7), StudyReminderSchedule.next(at(newYork, 2027, 11, 6, 8), sundays, false, newYork))
    }

    @Test fun aNewTimeZoneKeepsTheLocalTime() {
        // Set again after the move (TIMEZONE_CHANGED): 20:00 in Tokyo, not 20:00 New York time.
        val now = at(tokyo, 2027, 3, 1, 12)
        assertEquals(at(tokyo, 2027, 3, 1, 20), StudyReminderSchedule.next(now, everyDay, false, tokyo))
    }

    @Test fun anAlarmIsShownOnlyNearItsTimeOnAChosenDay() {
        assertTrue(StudyReminderSchedule.due(at(utc, 2027, 3, 1, 20), everyDay, utc))
        assertTrue(StudyReminderSchedule.due(at(utc, 2027, 3, 1, 21), everyDay, utc))
        assertFalse(StudyReminderSchedule.due(at(utc, 2027, 3, 1, 19, 59), everyDay, utc))
        assertFalse(StudyReminderSchedule.due(at(utc, 2027, 3, 1, 23, 30), everyDay, utc))
        // Monday is not a weekend day.
        assertFalse(StudyReminderSchedule.due(at(utc, 2027, 3, 1, 8, 30), weekends, utc))
        assertTrue(StudyReminderSchedule.due(at(utc, 2027, 3, 6, 8, 45), weekends, utc))
        // An alarm set for 20:00 New York time, going off after a move to Tokyo, is the wrong hour there.
        assertFalse(StudyReminderSchedule.due(at(newYork, 2027, 3, 1, 20), everyDay, tokyo))
    }

    @Test fun theDaysAreKeptAsSevenBits() {
        assertEquals(0b1111111, everyDay.dayBits)
        assertEquals(setOf(SATURDAY, SUNDAY), StudyReminderSettings.daysOf(weekends.dayBits))
        assertEquals(setOf(MONDAY, FRIDAY), StudyReminderSettings.daysOf(0b0010001))
        assertEquals(DayOfWeek.entries.toSet(), StudyReminderSettings.daysOf(0b1111111))
        assertTrue(everyDay.everyDay)
        assertFalse(weekends.everyDay)
    }

    @Test fun aStudyReminderDayIsTheDaysOnlyNotice() {
        // 1 March 2027 is a Monday. Weekends: the plans' reminders come Monday to Friday only.
        assertTrue(ReminderDay.covers(weekends, java.time.LocalDate.of(2027, 3, 6)))
        assertFalse(ReminderDay.covers(weekends, java.time.LocalDate.of(2027, 3, 1)))
        assertFalse(ReminderDay.covers(null, java.time.LocalDate.of(2027, 3, 6)))
        // A plan reminder at 7:00 asked on Friday evening: not Saturday or Sunday, Monday.
        assertEquals(at(utc, 2027, 3, 8, 7), ReminderDay.nextPlanReminder(at(utc, 2027, 3, 5, 20), 7 * 60, false, weekends, utc))
        assertEquals(at(utc, 2027, 3, 2, 7), ReminderDay.nextPlanReminder(at(utc, 2027, 3, 1, 20), 7 * 60, false, weekends, utc))
        // With no study reminder, as before: today while ahead, unless read today.
        assertEquals(at(utc, 2027, 3, 1, 7), ReminderDay.nextPlanReminder(at(utc, 2027, 3, 1, 6), 7 * 60, false, null, utc))
        assertEquals(at(utc, 2027, 3, 2, 7), ReminderDay.nextPlanReminder(at(utc, 2027, 3, 1, 6), 7 * 60, true, null, utc))
        // A study reminder every day: the plans' reminders never come; it names their reading.
        assertNull(ReminderDay.nextPlanReminder(at(utc, 2027, 3, 1, 6), 7 * 60, false, everyDay, utc))
    }

    @Test fun aPlanReadingFinishedTodayStopsTheStudyReminder() {
        val plan = ReadingPlan("test", "r1", (1..3).map { PlanDay(listOf(PlanReading(listOf(PlanPart.parse("GEN $it")!!)))) })
        val started = PlanProgress().start(plan, 1, at(utc, 2027, 2, 27, 6))
        val now = at(utc, 2027, 3, 1, 20)
        assertFalse(ReminderDay.planReadOn(now, listOfNotNull(started.status(plan)), utc))
        val ticked = started.setReading(true, plan, 1, 0, at(utc, 2027, 3, 1, 9))
        assertTrue(ReminderDay.planReadOn(now, listOfNotNull(ticked.status(plan)), utc))
        assertFalse(ReminderDay.planReadOn(at(utc, 2027, 3, 2, 9), listOfNotNull(ticked.status(plan)), utc))
    }
}
