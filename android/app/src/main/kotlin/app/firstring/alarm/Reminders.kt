package app.firstring.alarm

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.Calendar

/** Small helpers shared by the reminder notifications below. */
internal object Notif {
    const val CH_UPCOMING = "upcoming"
    const val CH_WAKE_CHECK = "wake_check"
    const val CH_MISSED = "missed"
    const val CH_INTENTION = "intention"
    const val CH_BEDTIME = "bedtime"

    fun nm(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun ensureChannels(c: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = nm(c)
        fun ch(id: String, name: String, importance: Int, desc: String, quiet: Boolean = true) {
            if (nm.getNotificationChannel(id) != null) return
            nm.createNotificationChannel(NotificationChannel(id, name, importance).apply {
                description = desc
                if (quiet) { setSound(null, null); enableVibration(false) }
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            })
        }
        ch(CH_UPCOMING, "Upcoming alarms", NotificationManager.IMPORTANCE_LOW, "Heads-up before an alarm, with Skip")
        ch(CH_WAKE_CHECK, "Wake-up check", NotificationManager.IMPORTANCE_HIGH, "\"Still up?\" after you turn an alarm off", quiet = false)
        ch(CH_MISSED, "Missed alarms", NotificationManager.IMPORTANCE_DEFAULT, "An alarm rang and nobody turned it off")
        ch(CH_INTENTION, "Today's plan", NotificationManager.IMPORTANCE_DEFAULT, "Midday and evening check-ins on today's plan", quiet = false)
        ch(CH_BEDTIME, "Bedtime", NotificationManager.IMPORTANCE_DEFAULT, "Wind-down and bedtime reminders", quiet = false)
    }

    fun flags() = PendingIntent.FLAG_UPDATE_CURRENT or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)

    /** Broadcast to [ReminderReceiver]. */
    fun broadcast(c: Context, action: String, code: Int, extras: Intent.() -> Unit = {}): PendingIntent =
        PendingIntent.getBroadcast(c, code, Intent(c, ReminderReceiver::class.java).setAction(action).apply(extras), flags())

    /** Opens the app (optionally on a tab). */
    fun openApp(c: Context, code: Int, tab: Int = -1): PendingIntent = PendingIntent.getActivity(
        c, code,
        Intent(c, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (tab >= 0) putExtra(MainActivity.EXTRA_OPEN_TAB, tab)
        },
        flags(),
    )

    fun post(c: Context, id: Int, b: NotificationCompat.Builder) {
        try {
            ensureChannels(c)
            nm(c).notify(id, b.build())
        } catch (e: Exception) {
            Log.e("Notif", "Posting $id failed", e) // e.g. notifications not allowed
        }
    }

    fun cancel(c: Context, id: Int) {
        try { nm(c).cancel(id) } catch (_: Exception) {}
    }

    fun time(c: Context, at: Long): String = android.text.format.DateFormat.getTimeFormat(c).format(java.util.Date(at))

    /** Inexact but Doze-friendly trigger, for notices that can be a few minutes late. */
    fun scheduleSoft(c: Context, op: PendingIntent, at: Long) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, op)
        } catch (e: Exception) {
            Log.e("Notif", "scheduleSoft failed", e)
        }
    }

    fun unschedule(c: Context, op: PendingIntent) {
        val am = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(op)
        op.cancel()
    }
}

/**
 * "Upcoming alarm" notice [AlarmPrefs.Defaults.upcomingMin] minutes before each group's next ring,
 * with a Skip button (repeating: skip the next run; once: turn it off).
 */
object Upcoming {
    const val ACTION_SHOW = "app.firstring.alarm.UPCOMING_SHOW"
    const val ACTION_SKIP = "app.firstring.alarm.UPCOMING_SKIP"
    const val EXTRA_GROUP = "GROUP_ID"

    /** Earliest next ring of an enabled group, or null. */
    fun nextRing(g: AlarmStore.Group, now: Long = System.currentTimeMillis()): Long? =
        if (!g.enabled || g.alarms.isEmpty()) null else g.alarms.minOf { AlarmScheduler.nextTrigger(g, it, now) }

    private fun showIntent(c: Context, groupId: Int) =
        Notif.broadcast(c, ACTION_SHOW, RequestCodes.upcoming(groupId)) { putExtra(EXTRA_GROUP, groupId) }

    /** (Re)plan the notice for [groupId]: cancel the old one, post now if inside the window, else schedule. */
    fun refresh(c: Context, groupId: Int) {
        try {
            Notif.unschedule(c, showIntent(c, groupId))
            Notif.cancel(c, NotifIds.upcoming(groupId))
            val lead = AlarmPrefs.get(c).upcomingMin
            val g = AlarmStore.load(c).find { it.id == groupId } ?: return
            if (lead <= 0 || g.opts.deleteAfterRing) return // naps don't need a heads-up
            val now = System.currentTimeMillis()
            val at = nextRing(g, now) ?: return
            val showAt = at - lead * 60_000L
            when {
                showAt > now -> Notif.scheduleSoft(c, showIntent(c, groupId), showAt)
                at - now > 60_000 -> post(c, g, at)
            }
        } catch (e: Exception) {
            Log.e("Upcoming", "refresh $groupId failed", e)
        }
    }

    fun refreshAll(c: Context) = AlarmStore.load(c).forEach { refresh(c, it.id) }

    /** Remove a deleted group's notice. */
    fun clear(c: Context, groupId: Int) {
        Notif.unschedule(c, showIntent(c, groupId))
        Notif.cancel(c, NotifIds.upcoming(groupId))
    }

    fun onShow(c: Context, groupId: Int) {
        val g = AlarmStore.load(c).find { it.id == groupId } ?: return
        val at = nextRing(g) ?: return
        if (at - System.currentTimeMillis() <= 60_000) return
        post(c, g, at)
    }

    private fun post(c: Context, g: AlarmStore.Group, at: Long) {
        val title = (g.label ?: "Upcoming alarm") + " · " + Notif.time(c, at)
        // Same request code as the show trigger is fine: a different action makes it a different PendingIntent.
        val skip = Notif.broadcast(c, ACTION_SKIP, RequestCodes.upcoming(g.id)) { putExtra(EXTRA_GROUP, g.id) }
        Notif.post(
            c, NotifIds.upcoming(g.id),
            NotificationCompat.Builder(c, Notif.CH_UPCOMING)
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle(title)
                .setContentText(if (g.repeats) "Skip just this one if you're already up" else "Turn it off if you're already up")
                .setWhen(at)
                .setShowWhen(true)
                .setContentIntent(Notif.openApp(c, RequestCodes.upcoming(g.id)))
                .addAction(R.drawable.ic_n_close, if (g.repeats) "Skip" else "Turn off", skip)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setOnlyAlertOnce(true)
                .setAutoCancel(true)
                .setTimeoutAfter(maxOf(60_000L, at - System.currentTimeMillis()))
        )
    }

    fun onSkip(c: Context, groupId: Int) {
        val g = AlarmStore.load(c).find { it.id == groupId } ?: return
        if (g.repeats) AlarmStore.skipNext(c, groupId) else AlarmStore.setEnabled(c, groupId, false)
        refresh(c, groupId)
        MainActivity.notifyAlarmsChanged()
    }
}

/**
 * Wake-up check: [RingSpec.wakeCheckMin] minutes after OFF, a "Still up?" notification.
 * No tap within [TIMEOUT_MS] -> the alarm rings again (logged as a ring with rc = true).
 * Pending checks are saved so a reboot in between restores them.
 */
object WakeCheck {
    const val ACTION_CHECK = "app.firstring.alarm.WAKE_CHECK"
    const val ACTION_OK = "app.firstring.alarm.WAKE_OK"
    const val ACTION_TIMEOUT = "app.firstring.alarm.WAKE_TIMEOUT"
    const val EXTRA_ID = "ALARM_ID"
    const val TIMEOUT_MS = 90_000L
    private const val PREFS = "wake_check"

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun checkIntent(c: Context, id: Int) =
        Notif.broadcast(c, ACTION_CHECK, RequestCodes.wakeCheck(id)) { putExtra(EXTRA_ID, id) }

    private fun timeoutIntent(c: Context, id: Int) =
        Notif.broadcast(c, ACTION_TIMEOUT, RequestCodes.wakeTimeout(id)) { putExtra(EXTRA_ID, id) }

    /** OFF on an alarm with a wake-up check: plan the check. */
    fun schedule(c: Context, alarmId: Int, minutes: Int) {
        if (minutes <= 0 || !AlarmScheduler.isUserAlarm(alarmId)) return
        val at = System.currentTimeMillis() + minutes * 60_000L
        prefs(c).edit().putLong("c$alarmId", at).apply()
        AlarmScheduler.scheduleExact(c, checkIntent(c, alarmId), at)
    }

    fun onCheck(c: Context, alarmId: Int) {
        prefs(c).edit().remove("c$alarmId").putLong("t$alarmId", System.currentTimeMillis() + TIMEOUT_MS).apply()
        val ok = Notif.broadcast(c, ACTION_OK, RequestCodes.wakeCheck(alarmId)) { putExtra(EXTRA_ID, alarmId) }
        Notif.post(
            c, NotifIds.WAKE_CHECK,
            NotificationCompat.Builder(c, Notif.CH_WAKE_CHECK)
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle("Still up?")
                .setContentText("Tap “I'm up” within 90 seconds, or the alarm rings again.")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setContentIntent(ok) // tapping the notice also counts: you're awake
                .addAction(R.drawable.ic_n_play, "I'm up", ok)
                .setAutoCancel(true)
                .setTimeoutAfter(TIMEOUT_MS)
        )
        AlarmScheduler.scheduleExact(c, timeoutIntent(c, alarmId), System.currentTimeMillis() + TIMEOUT_MS)
    }

    fun onOk(c: Context, alarmId: Int) {
        Notif.unschedule(c, timeoutIntent(c, alarmId))
        Notif.cancel(c, NotifIds.WAKE_CHECK)
        val had = prefs(c).contains("t$alarmId")
        prefs(c).edit().remove("t$alarmId").apply()
        if (had) RingLog.log(c, "wakeok", alarmId)
    }

    fun onTimeout(c: Context, alarmId: Int) {
        if (!prefs(c).contains("t$alarmId")) return // already answered
        prefs(c).edit().remove("t$alarmId").apply()
        Notif.cancel(c, NotifIds.WAKE_CHECK)
        val now = Calendar.getInstance()
        c.sendBroadcast(Intent(c, AlarmReceiver::class.java).apply {
            action = AlarmScheduler.ACTION_ALARM
            putExtra(AlarmScheduler.EXTRA_ID, alarmId)
            putExtra(AlarmScheduler.EXTRA_SNOOZE, true) // like a snooze: the group itself is untouched
            putExtra(AlarmScheduler.EXTRA_RECHECK, true)
            putExtra(AlarmScheduler.EXTRA_HOUR, now.get(Calendar.HOUR_OF_DAY))
            putExtra(AlarmScheduler.EXTRA_MINUTE, now.get(Calendar.MINUTE))
        })
    }

    /** After a reboot: put back checks that are still ahead; drop the rest. */
    fun restore(c: Context) {
        val now = System.currentTimeMillis()
        val p = prefs(c)
        p.all.forEach { (k, v) ->
            val id = k.drop(1).toIntOrNull()
            val at = v as? Long
            if (id == null || at == null || at <= now || !k.startsWith("c")) p.edit().remove(k).apply()
            else AlarmScheduler.scheduleExact(c, checkIntent(c, id), at)
        }
    }

    /** The alarm's group was deleted / turned off in the app: drop its pending check. */
    fun cancel(c: Context, alarmId: Int) {
        Notif.unschedule(c, checkIntent(c, alarmId))
        Notif.unschedule(c, timeoutIntent(c, alarmId))
        prefs(c).edit().remove("c$alarmId").remove("t$alarmId").apply()
    }
}

/** "Missed alarm" notice after auto-silence. */
object Missed {
    fun post(c: Context, alarmId: Int, hour: Int, minute: Int, minutes: Int) {
        val label = AlarmScheduler.ringLabel(c, alarmId)
        val at = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, minute)
        }.timeInMillis
        Notif.post(
            c, NotifIds.MISSED,
            NotificationCompat.Builder(c, Notif.CH_MISSED)
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle("Missed alarm · " + Notif.time(c, at))
                .setContentText((label?.let { "$it · " } ?: "") + "It rang for $minutes min and was silenced")
                .setContentIntent(Notif.openApp(c, NotifIds.MISSED))
                .setAutoCancel(true)
        )
    }
}
