package com.manugames.geneva

import com.manugames.geneva.core.PlanDay
import com.manugames.geneva.core.PlanPart
import com.manugames.geneva.core.PlanProgress
import com.manugames.geneva.core.PlanReading
import com.manugames.geneva.core.PlanReminderSchedule
import com.manugames.geneva.core.ReadingPlan
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** When a reading plan's daily reminder comes, and when it does not (PlanReminderSchedule). */
class PlanReminderScheduleTests {
    private val utc = ZoneOffset.UTC
    private val newYork = ZoneId.of("America/New_York")
    private fun at(zone: ZoneId, y: Int, m: Int, d: Int, h: Int, min: Int = 0): Long =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toInstant().toEpochMilli()
    private val threeDays = ReadingPlan("test", "r1", (1..3).map { PlanDay(listOf(PlanReading(listOf(PlanPart.parse("GEN $it")!!)))) })

    @Test fun theReminderComesTodayWhileItsTimeIsAhead() {
        assertEquals(at(utc, 2027, 3, 1, 7), PlanReminderSchedule.next(at(utc, 2027, 3, 1, 6, 30), 7 * 60, false, utc))
    }

    @Test fun onceTheTimeHasPassedItComesTomorrow() {
        assertEquals(at(utc, 2027, 3, 2, 7), PlanReminderSchedule.next(at(utc, 2027, 3, 1, 7), 7 * 60, false, utc))
        assertEquals(at(utc, 2027, 3, 2, 7), PlanReminderSchedule.next(at(utc, 2027, 3, 1, 22), 7 * 60, false, utc))
    }

    @Test fun aDayAlreadyReadGetsNoReminder() {
        assertEquals(at(utc, 2027, 3, 2, 21, 15), PlanReminderSchedule.next(at(utc, 2027, 3, 1, 6), 21 * 60 + 15, true, utc))
    }

    @Test fun summerTimeKeepsTheHourTheReaderChose() {
        // Clocks go forward in New York on 14 March 2027: the 7:00 reminder is still at 7:00.
        assertEquals(at(newYork, 2027, 3, 14, 7), PlanReminderSchedule.next(at(newYork, 2027, 3, 13, 8), 7 * 60, false, newYork))
        assertEquals(at(newYork, 2027, 11, 7, 7), PlanReminderSchedule.next(at(newYork, 2027, 11, 6, 8), 7 * 60, false, newYork))
    }

    @Test fun onlyAFollowedRunningPlanHasAReminder() {
        val started = PlanProgress().start(threeDays, 1, at(utc, 2027, 3, 1, 6))
        assertTrue(PlanReminderSchedule.wanted(started.status(threeDays)))
        assertFalse(PlanReminderSchedule.wanted(null))
        assertFalse(PlanReminderSchedule.wanted(started.pause("test", at(utc, 2027, 3, 1, 8)).status(threeDays)))
        var finished = started
        for (day in 1..3) finished = finished.setReading(true, threeDays, day, 0, at(utc, 2027, 3, 1, 9))
        assertFalse(PlanReminderSchedule.wanted(finished.status(threeDays)))
    }

    @Test fun readingInThePlanCountsForThatDayOnly() {
        val progress = PlanProgress().start(threeDays, 1, at(utc, 2027, 3, 1, 6))
            .setReading(true, threeDays, 1, 0, at(newYork, 2027, 3, 1, 23))
        val status = progress.status(threeDays)!!
        assertTrue(PlanReminderSchedule.readOn(status, at(newYork, 2027, 3, 1, 23, 30), newYork))
        assertFalse(PlanReminderSchedule.readOn(status, at(newYork, 2027, 3, 2, 6), newYork))
        // The same moment is already the next day in UTC.
        assertFalse(PlanReminderSchedule.readOn(status, at(newYork, 2027, 3, 1, 18), utc))
    }
}
