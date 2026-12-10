package app.firstring.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/** AlarmManager fired: start AlarmService right away, then update the store (Once -> off, repeat -> next) and log it. */
class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1)
        val fromSnooze = intent.getBooleanExtra(AlarmScheduler.EXTRA_SNOOZE, false)
        val recheck = intent.getBooleanExtra(AlarmScheduler.EXTRA_RECHECK, false)
        Log.d(TAG, "Alarm $alarmId received (snooze=$fromSnooze, recheck=$recheck)")

        // Ring first: nothing below may delay or block the sound. The service handles the activity.
        try {
            val serviceIntent = Intent(context, AlarmService::class.java).apply {
                putExtra(AlarmScheduler.EXTRA_HOUR, intent.getIntExtra(AlarmScheduler.EXTRA_HOUR, 0))
                putExtra(AlarmScheduler.EXTRA_MINUTE, intent.getIntExtra(AlarmScheduler.EXTRA_MINUTE, 0))
                putExtra(AlarmScheduler.EXTRA_ID, alarmId)
                if (recheck) putExtra(AlarmScheduler.EXTRA_RECHECK, true)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(serviceIntent)
            else context.startService(serviceIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start service", e)
        }

        // Bookkeeping (disk I/O) off the main thread; goAsync keeps the alarm's wake lock until it's done.
        val app = context.applicationContext
        Io.async(this) {
            // skips timer / test inside; rc = rang again because a wake-up check wasn't answered
            RingLog.log(app, "ring", alarmId) { it.put("snz", fromSnooze); if (recheck) it.put("rc", true) }
            try {
                when {
                    alarmId == AlarmScheduler.TIMER_ID -> TimerStore.onRang(app)
                    alarmId == AlarmScheduler.TEST_ID -> {} // nothing to update, just ring
                    fromSnooze -> AlarmScheduler.snoozeRang(app, alarmId) // don't touch the group
                    alarmId != -1 -> AlarmStore.onFired(app, alarmId)?.let { g ->
                        Upcoming.refresh(app, g.id) // next run's heads-up
                        MainActivity.notifyAlarmsChanged()
                    }
                }
            } catch (e: Exception) {
                Log.e(TAG, "Updating after ring $alarmId failed", e)
            }
        }
    }

    private companion object {
        const val TAG = "AlarmReceiver"
    }
}
