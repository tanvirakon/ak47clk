package app.firstring.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/** Notification buttons: timer / stopwatch controls + swipe, and "Turn off" on a ringing alarm. */
class ClockActionReceiver : BroadcastReceiver() {
    companion object {
        const val TIMER_TOGGLE = "app.firstring.alarm.TIMER_TOGGLE"
        const val TIMER_ADD = "app.firstring.alarm.TIMER_ADD"
        const val TIMER_CANCEL = "app.firstring.alarm.TIMER_CANCEL"
        const val TIMER_SWIPED = "app.firstring.alarm.TIMER_SWIPED"
        const val SW_TOGGLE = "app.firstring.alarm.SW_TOGGLE"
        const val SW_LAP = "app.firstring.alarm.SW_LAP"
        const val SW_RESET = "app.firstring.alarm.SW_RESET"
        const val SW_SWIPED = "app.firstring.alarm.SW_SWIPED"
    }

    override fun onReceive(c: Context, intent: Intent) {
        try {
            if (intent.action == Ringing.ACTION_OFF) {
                Ringing.stop(c)
                return
            }
            when (intent.action) {
                TIMER_TOGGLE -> TimerStore.toggle(c)
                TIMER_ADD -> TimerStore.addMinute(c)
                TIMER_CANCEL -> TimerStore.cancel(c)
                // Swiped: paused -> reset; running (Android 14+ lets you swipe) -> put it back.
                TIMER_SWIPED -> if (TimerStore.state(c).paused) TimerStore.cancel(c) else ClockNotif.timer(c)
                SW_TOGGLE -> StopwatchStore.toggle(c)
                SW_LAP -> StopwatchStore.lap(c)
                SW_RESET -> StopwatchStore.reset(c)
                SW_SWIPED -> if (StopwatchStore.state(c).running) ClockNotif.stopwatch(c) else StopwatchStore.reset(c)
                else -> return
            }
            MainActivity.notifyClockChanged() // app open? refresh the tab
        } catch (e: Exception) {
            Log.e("ClockAction", "Action ${intent.action} failed", e)
        }
    }
}
