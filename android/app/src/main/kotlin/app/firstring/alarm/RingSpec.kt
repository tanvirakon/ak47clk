package app.firstring.alarm

import android.content.Context

/**
 * Everything one ring needs, resolved from the alarm's own options + Settings.
 * Timer and test alarm: Settings tone/vibration, no snooze, no wake-up tasks.
 */
data class RingSpec(
    val userAlarm: Boolean,
    val tone: String?,
    val fadeInSec: Int,
    /** Loud mode %, or null for the phone's alarm volume. */
    val volume: Int?,
    val vibrate: Boolean,
    /** Snooze length; 0 = this ring can't be snoozed. */
    val snoozeMin: Int,
    /** 0 = unlimited. */
    val maxSnoozes: Int,
    val barriers: List<Barrier>,
    val wakeCheckMin: Int,
    val askIntention: Boolean,
) {
    val hasBarriers get() = barriers.isNotEmpty()

    companion object {
        fun of(c: Context, alarmId: Int): RingSpec {
            val o = try { AlarmStore.optsFor(c, alarmId) } catch (_: Exception) { null }
            val vibrateDefault = RingtoneStore.vibrate(c)
            if (o == null) {
                return RingSpec(
                    userAlarm = AlarmScheduler.isUserAlarm(alarmId), tone = null, fadeInSec = 0, volume = null,
                    vibrate = vibrateDefault,
                    // A user alarm whose group vanished still gets the old default snooze.
                    snoozeMin = if (AlarmScheduler.isUserAlarm(alarmId)) 10 else 0,
                    maxSnoozes = 0, barriers = emptyList(), wakeCheckMin = 0, askIntention = false,
                )
            }
            return RingSpec(
                userAlarm = true,
                tone = o.tone,
                fadeInSec = o.fadeInSec,
                volume = o.volume,
                vibrate = o.vibrate ?: vibrateDefault,
                snoozeMin = o.snoozeMin,
                maxSnoozes = o.maxSnoozes,
                barriers = o.barriers,
                wakeCheckMin = o.wakeCheckMin,
                askIntention = o.askIntention,
            )
        }
    }
}
