package com.example.ak47clk

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject

/**
 * The ring going on right now (AlarmService and/or the ring screen) and stopping it from OUTSIDE
 * the ring screen: the app's "Alarm ringing" banner, the notification's Turn off button, and
 * turning off / deleting the group in the app. Same effect as OFF on the ring screen (this ring only).
 * Main thread only.
 */
object Ringing {
    const val ACTION_OFF = "com.example.ak47clk.RING_OFF"

    /** Alarm id ringing right now, or null. */
    fun currentId(): Int? = AlarmService.getInstance()?.ringingId ?: AlarmActivity.current()?.alarmId

    /** For the app banner: {id, title, hour, minute}, or null when nothing rings. */
    fun infoJson(c: Context): String? {
        val id = currentId() ?: return null
        val (h, m) = AlarmService.getInstance()?.ringTime ?: AlarmActivity.current()?.ringTime ?: (0 to 0)
        return JSONObject()
            .put("id", id)
            .put("title", AlarmScheduler.ringLabel(c, id) ?: "Alarm")
            .put("hour", h)
            .put("minute", m)
            .toString()
    }

    /** Turn off whatever is ringing (logged as "off", like the ring screen). */
    fun stop(c: Context) {
        val id = currentId() ?: return
        val screen = AlarmActivity.current()
        if (screen != null) {
            screen.turnOffFromOutside() // logs, stops the service, closes the screen
        } else {
            RingLog.log(c, "off", id)
            AlarmService.requestStop(id)
        }
    }

    /** The app turned a group off / deleted it: if one of its alarms is ringing, stop it too. */
    fun stopIfInGroup(c: Context, groupId: Int) {
        val id = currentId() ?: return
        if (AlarmStore.findByAlarmId(c, id)?.id == groupId) stop(c)
    }

    fun stopIfAlarm(c: Context, alarmId: Int) {
        if (currentId() == alarmId) stop(c)
    }

    /** Intent that opens the ring screen for this ring. */
    fun screenIntent(c: Context, id: Int, hour: Int, minute: Int) = Intent(c, AlarmActivity::class.java).apply {
        putExtra(AlarmScheduler.EXTRA_HOUR, hour)
        putExtra(AlarmScheduler.EXTRA_MINUTE, minute)
        putExtra(AlarmScheduler.EXTRA_ID, id)
        addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
        )
    }

    /** Notification tap: back to the ring screen (it's hidden from Recents, so this is the way back). */
    fun openScreenIntent(c: Context, id: Int, hour: Int, minute: Int): PendingIntent =
        PendingIntent.getActivity(c, hour * 100 + minute, screenIntent(c, id, hour, minute), flags())

    /** "Turn off" notification button. */
    fun offAction(c: Context): NotificationCompat.Action {
        val pi = PendingIntent.getBroadcast(
            c, 0, Intent(c, ClockActionReceiver::class.java).setAction(ACTION_OFF), flags()
        )
        return NotificationCompat.Action(R.drawable.ic_n_close, "Turn off", pi)
    }

    private fun flags() = PendingIntent.FLAG_UPDATE_CURRENT or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
}
