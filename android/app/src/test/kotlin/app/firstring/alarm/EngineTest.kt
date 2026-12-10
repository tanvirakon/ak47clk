package app.firstring.alarm

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import kotlin.random.Random

/** Pure logic of the alarm engine: wake-up tasks, ring maths, request-code ranges, bedtime triggers. */
class EngineTest {
    // ---------------- math task ----------------

    @Test fun math_isFourDigitAndNeverNegative() {
        val rnd = Random(42)
        repeat(5_000) {
            val s = MathBarrier.next(rnd)
            assertTrue(s.a in 1000..9999 && s.b in 1000..9999)
            assertTrue("negative: ${s.text}", s.answer >= 0)
            if (!s.plus) assertTrue(s.a >= s.b)
        }
    }

    @Test fun math_usesBothOperators() {
        val rnd = Random(7)
        val ops = (1..200).map { MathBarrier.next(rnd).plus }.toSet()
        assertEquals(setOf(true, false), ops)
    }

    @Test fun math_checksTypedAnswer() {
        val s = MathBarrier.Sum(1234, 2342, true)
        assertEquals("1234 + 2342", s.text)
        assertTrue(MathBarrier.isRight(s, "3576"))
        assertTrue(MathBarrier.isRight(s, " 35 76 "))
        assertFalse(MathBarrier.isRight(s, "3577"))
        assertFalse(MathBarrier.isRight(s, ""))
        assertTrue(MathBarrier.isRight(MathBarrier.Sum(5000, 1200, false), "3800"))
    }

    // ---------------- typing task ----------------

    @Test fun phrase_ignoresCaseSpacesAndEndPunctuation() {
        assertTrue(PhraseBarrier.matches("Let's do it", "  let's   DO it!! "))
        assertTrue(PhraseBarrier.matches("I'm the first millionaire of my family.", "i’m the first millionaire of my family"))
        assertFalse(PhraseBarrier.matches("I am the GOAT", "I am a GOAT"))
        assertFalse(PhraseBarrier.matches("Let's do it", "Lets do it"))
    }

    @Test fun phrase_pickReturnsAQuote() {
        assertTrue(PhraseBarrier.pick(Random(1)) in PhraseBarrier.quotes)
    }

    // ---------------- ring maths ----------------

    @Test fun fade_risesFromQuietToFull() {
        assertEquals(1f, RingMath.fadeVolume(0, 0), 0f)
        assertEquals(0.05f, RingMath.fadeVolume(0, 30_000), 0.001f)
        val mid = RingMath.fadeVolume(15_000, 30_000)
        assertTrue(mid > 0.05f && mid < 1f)
        assertTrue(RingMath.fadeVolume(20_000, 30_000) > mid)
        assertEquals(1f, RingMath.fadeVolume(30_000, 30_000), 0f)
        assertEquals(1f, RingMath.fadeVolume(99_000, 30_000), 0f)
    }

    @Test fun snoozesLeft_countsDownAndUnlimitedIsNull() {
        assertNull(RingMath.snoozesLeft(0, 5))
        assertEquals(3, RingMath.snoozesLeft(3, 0))
        assertEquals(1, RingMath.snoozesLeft(3, 2))
        assertEquals(0, RingMath.snoozesLeft(3, 3))
        assertEquals(0, RingMath.snoozesLeft(3, 9))
    }

    @Test fun loudIndex_isAtLeastOneAndAtMostMax() {
        assertEquals(15, RingMath.loudIndex(100, 15))
        assertEquals(8, RingMath.loudIndex(50, 15))
        assertEquals(1, RingMath.loudIndex(1, 15))
        assertEquals(1, RingMath.loudIndex(0, 7))
    }

    // ---------------- request codes ----------------

    @Test fun requestCodeRanges_dontOverlap() {
        val maxId = RequestCodes.MAX_ID
        val ranges = listOf(
            "legacy" to (0..2_359),
            "fixed" to (RequestCodes.INTENTION_MIDDAY..RequestCodes.FIXED_LAST),
            "test" to (RequestCodes.TEST..RequestCodes.TEST),
            "timer" to (RequestCodes.TIMER..RequestCodes.TIMER_LAST),
            "alarm" to (RequestCodes.FIRST_ID..maxId),
            "snooze" to (RequestCodes.snooze(maxId)..RequestCodes.snooze(RequestCodes.FIRST_ID)),
            "upcoming" to (RequestCodes.upcoming(RequestCodes.FIRST_ID)..RequestCodes.upcoming(maxId)),
            "wakeCheck" to (RequestCodes.wakeCheck(RequestCodes.FIRST_ID)..RequestCodes.wakeCheck(maxId)),
            "wakeTimeout" to (RequestCodes.wakeTimeout(RequestCodes.FIRST_ID)..RequestCodes.wakeTimeout(maxId)),
        )
        for (i in ranges.indices) for (j in i + 1 until ranges.size) {
            val (na, a) = ranges[i]
            val (nb, b) = ranges[j]
            assertTrue("$na overlaps $nb", a.last < b.first || b.last < a.first)
        }
        assertTrue(RequestCodes.wakeTimeout(maxId) > 0) // no Int overflow
    }

    // ---------------- options JSON ----------------

    @Test fun opts_roundTripAndDefaults() {
        val o = AlarmStore.Opts(
            tone = "content://x", volume = 80, fadeInSec = 60, vibrate = false, snoozeMin = 5, maxSnoozes = 2,
            barriers = listOf(Barrier(Barrier.MATH, count = 3), Barrier(Barrier.TYPE, phrase = "Let's do it")),
            wakeCheckMin = 5, askIntention = true, deleteAfterRing = false,
        )
        assertEquals(o, AlarmStore.Opts.fromJson(o.toJson()))
        assertEquals(AlarmStore.Opts(), AlarmStore.Opts.fromJson(null))
        assertEquals(AlarmStore.Opts(), AlarmStore.Opts.parse("not json"))
    }

    @Test fun opts_clampsBadValues() {
        val o = AlarmStore.Opts.parse(
            """{"snoozeMin":999,"maxSnoozes":-3,"volume":500,"barriers":[{"type":"math","count":40},{"type":"dance"},{"type":"type","phrase":"   "}]}"""
        )
        assertEquals(60, o.snoozeMin)
        assertEquals(0, o.maxSnoozes)
        assertEquals(100, o.volume)
        assertEquals(listOf(Barrier(Barrier.MATH, count = 5), Barrier(Barrier.TYPE, phrase = null)), o.barriers)
    }

    // ---------------- bedtime ----------------

    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int): Long = Calendar.getInstance().apply {
        clear(); set(y, mo - 1, d, h, mi, 0)
    }.timeInMillis

    @Test fun bedtime_nextTriggerUsesWeekdayAndLead() {
        // 2026-12-10 is a Thursday (DAY_OF_WEEK 5 -> index 4).
        val bed = IntArray(7) { -1 }.also { it[4] = 23 * 60; it[5] = 23 * 60 + 30 }
        val now = at(2026, 12, 10, 20, 0)
        assertEquals(at(2026, 12, 10, 22, 30), Bedtime.nextTrigger(bed, 30, now))
        assertEquals(at(2026, 12, 10, 23, 0), Bedtime.nextTrigger(bed, 0, now))
        // Past Thursday's: Friday's.
        assertEquals(at(2026, 12, 11, 23, 30), Bedtime.nextTrigger(bed, 0, at(2026, 12, 10, 23, 5)))
        assertNull(Bedtime.nextTrigger(IntArray(7) { -1 }, 0, now))
    }

    @Test fun bedtime_afterMidnightBedtimeLandsNextDay() {
        // Bedtime 00:30 on Thursday's row = 00:30 at the start of Thursday... stored as 24*60+30 = next day.
        val bed = IntArray(7) { -1 }.also { it[4] = 24 * 60 + 30 }
        assertEquals(at(2026, 12, 11, 0, 30), Bedtime.nextTrigger(bed, 0, at(2026, 12, 10, 21, 0)))
    }
}
