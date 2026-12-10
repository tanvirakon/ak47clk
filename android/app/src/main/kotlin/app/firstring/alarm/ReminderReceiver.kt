package app.firstring.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Reminder notifications and their buttons: upcoming alarm + Skip, wake-up check (show / I'm up / timeout),
 * today's plan check-ins (Intentions) and bedtime reminders (Bedtime).
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val action = intent.action ?: return
        Io.async(this) {
            try {
                when (action) {
                    Upcoming.ACTION_SHOW -> Upcoming.onShow(app, intent.getIntExtra(Upcoming.EXTRA_GROUP, -1))
                    Upcoming.ACTION_SKIP -> Upcoming.onSkip(app, intent.getIntExtra(Upcoming.EXTRA_GROUP, -1))
                    WakeCheck.ACTION_CHECK -> WakeCheck.onCheck(app, intent.getIntExtra(WakeCheck.EXTRA_ID, -1))
                    WakeCheck.ACTION_OK -> WakeCheck.onOk(app, intent.getIntExtra(WakeCheck.EXTRA_ID, -1))
                    WakeCheck.ACTION_TIMEOUT -> WakeCheck.onTimeout(app, intent.getIntExtra(WakeCheck.EXTRA_ID, -1))
                    else -> Intentions.onAction(app, action, intent) || Bedtime.onAction(app, action, intent)
                }
            } catch (e: Exception) {
                Log.e("ReminderReceiver", "$action failed", e)
            }
        }
    }
}
