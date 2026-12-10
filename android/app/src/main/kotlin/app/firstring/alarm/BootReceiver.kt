package app.firstring.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * AlarmManager forgets everything on reboot, app update, or clock/timezone change.
 * Reschedule straight from AlarmStore - no need to open the app (Android blocks that anyway).
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Log.d("BootReceiver", "Rescheduling alarms after ${intent.action}")
        val app = context.applicationContext
        Io.async(this) {
            try {
                AlarmScheduler.rescheduleAll(app)
            } catch (e: Exception) {
                Log.e("BootReceiver", "Reschedule failed", e)
            }
        }
    }
}
