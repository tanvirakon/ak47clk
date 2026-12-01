package com.example.ak47clk

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar

/** Pure time math only (no Android calls): interval expansion, next ring, run start. */
class SchedulingTest {
    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int): Long = Calendar.getInstance().apply {
        clear(); set(y, mo - 1, d, h, mi, 0)
    }.timeInMillis

    private fun cal(t: Long) = Calendar.getInstance().apply { timeInMillis = t }

    private fun group(fromH: Int, fromM: Int, toH: Int, toM: Int, every: Int, days: Int): AlarmStore.Group {
        val alarms = AlarmStore.intervalTimes(fromH, fromM, toH, toM, every)
            .mapIndexed { i, (h, m) -> AlarmStore.Alarm(100_000 + i, h, m) }.toMutableList()
        return AlarmStore.Group(1, fromH, fromM, toH, toM, every, true, alarms, days = days)
    }

    private fun bit(dayOfWeek: Int) = 1 shl (dayOfWeek - 1)

    @Test fun intervalTimes_sameDay() {
        assertEquals(listOf(7 to 0, 7 to 10, 7 to 20), AlarmStore.intervalTimes(7, 0, 7, 20, 10))
    }

    @Test fun intervalTimes_wrapsPastMidnight() {
        assertEquals(listOf(23 to 30, 0 to 0, 0 to 30), AlarmStore.intervalTimes(23, 30, 0, 30, 30))
    }

    @Test fun intervalTimes_startEqualsEnd_isOneAlarm() {
        assertEquals(listOf(6 to 0), AlarmStore.intervalTimes(6, 0, 6, 0, 5))
    }

    @Test(expected = IllegalArgumentException::class)
    fun intervalTimes_zeroInterval_throws() {
        AlarmStore.intervalTimes(6, 0, 7, 0, 0)
    }

    @Test fun offsetOf_overnight() {
        val g = group(23, 0, 1, 0, 60, AlarmStore.DAILY)
        assertEquals(listOf(0, 60, 120), g.alarms.map { g.offsetOf(it) })
    }

    @Test fun nextTrigger_dailyLaterToday() {
        val g = group(7, 0, 7, 0, 5, AlarmStore.DAILY)
        val now = at(2026, 3, 4, 6, 0)
        assertEquals(at(2026, 3, 4, 7, 0), AlarmScheduler.nextTrigger(g, g.alarms[0], now))
    }

    @Test fun nextTrigger_dailyAlreadyPassed_isTomorrow() {
        val g = group(7, 0, 7, 0, 5, AlarmStore.DAILY)
        val now = at(2026, 3, 4, 8, 0)
        assertEquals(at(2026, 3, 5, 7, 0), AlarmScheduler.nextTrigger(g, g.alarms[0], now))
    }

    @Test fun nextTrigger_onlyOnPickedDay() {
        // Friday only. 2026-03-04 is a Wednesday -> next ring Friday 2026-03-06.
        val g = group(7, 0, 7, 0, 5, bit(Calendar.FRIDAY))
        val t = AlarmScheduler.nextTrigger(g, g.alarms[0], at(2026, 3, 4, 6, 0))
        assertEquals(Calendar.FRIDAY, cal(t).get(Calendar.DAY_OF_WEEK))
        assertEquals(at(2026, 3, 6, 7, 0), t)
    }

    @Test fun nextTrigger_overnightRunUsesStartDay() {
        // Friday-only run 11 PM -> 1 AM: the 1 AM alarm rings early Saturday, not Friday.
        val g = group(23, 0, 1, 0, 60, bit(Calendar.FRIDAY))
        val oneAm = g.alarms.last()
        val t = AlarmScheduler.nextTrigger(g, oneAm, at(2026, 3, 4, 12, 0))
        assertEquals(at(2026, 3, 7, 1, 0), t)
        assertEquals(Calendar.SATURDAY, cal(t).get(Calendar.DAY_OF_WEEK))
    }

    @Test fun nextTrigger_respectsSkipUntil() {
        val g = group(7, 0, 7, 0, 5, AlarmStore.DAILY)
        g.skipUntil = at(2026, 3, 5, 7, 0) + 1 // skip tomorrow's ring
        val t = AlarmScheduler.nextTrigger(g, g.alarms[0], at(2026, 3, 4, 8, 0))
        assertEquals(at(2026, 3, 6, 7, 0), t)
    }

    @Test fun nextTrigger_alwaysInFuture() {
        val g = group(0, 0, 23, 0, 60, AlarmStore.DAILY)
        val now = at(2026, 3, 4, 12, 30)
        g.alarms.forEach { assertTrue(AlarmScheduler.nextTrigger(g, it, now) > now) }
    }

    @Test fun runStart_mapsLaterAlarmBackToRunStart() {
        val g = group(23, 0, 1, 0, 60, AlarmStore.DAILY)
        // The 1 AM ring on 2026-03-05 belongs to the run that started 11 PM on 2026-03-04.
        assertEquals(at(2026, 3, 4, 23, 0), RingLog.runStart(g, g.alarms.last(), at(2026, 3, 5, 1, 0)))
        assertEquals(at(2026, 3, 4, 23, 0), RingLog.runStart(g, g.alarms.first(), at(2026, 3, 4, 23, 0)))
    }

    @Test fun isUserAlarm_excludesReservedIds() {
        assertTrue(AlarmScheduler.isUserAlarm(100_000))
        assertTrue(!AlarmScheduler.isUserAlarm(-1))
        assertTrue(!AlarmScheduler.isUserAlarm(AlarmScheduler.TIMER_ID))
        assertTrue(!AlarmScheduler.isUserAlarm(AlarmScheduler.TEST_ID))
    }
}
