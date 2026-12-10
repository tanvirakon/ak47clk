package app.firstring.alarm

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.util.Calendar

/**
 * Bedtime reminders. The app works out a bedtime for each weekday (wake time − sleep goal) and sends it here;
 * native stores it and posts a wind-down reminder [windDownMin] before it and a bedtime reminder at it.
 * Bedtimes are per day of week (Calendar.DAY_OF_WEEK − 1, Sun = 0), minutes after midnight, −1 = none.
 */
object Bedtime {
    private const val PREFS = "bedtime"
    private const val TAG = "Bedtime"
    const val ACTION_WIND_DOWN = "app.firstring.alarm.BED_WIND_DOWN"
    const val ACTION_BEDTIME = "app.firstring.alarm.BED_TIME"

    /** Bedtime tab index in the app. */
    private const val TAB_BEDTIME = 2

    data class Config(
        val enabled: Boolean = false,
        val bedtimes: IntArray = IntArray(7) { -1 },
        val windDown: Boolean = true,
        val windDownMin: Int = 30,
        val remind: Boolean = true,
    )

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Raw JSON from the app (also holds UI-only fields like wake times / goal, returned untouched). */
    fun json(c: Context): String = prefs(c).getString("json", null) ?: "{}"

    fun config(c: Context): Config = try {
        val o = JSONObject(json(c))
        val arr = o.optJSONArray("bedtimes")
        Config(
            enabled = o.optBoolean("enabled", false),
            bedtimes = IntArray(7) { i -> arr?.optInt(i, -1) ?: -1 },
            windDown = o.optBoolean("windDown", true),
            windDownMin = o.optInt("windDownMin", 30).coerceIn(5, 120),
            remind = o.optBoolean("remind", true),
        )
    } catch (e: Exception) {
        Log.e(TAG, "Bad bedtime config", e)
        Config()
    }

    fun set(c: Context, json: String) {
        JSONObject(json) // validate
        prefs(c).edit().putString("json", json).commit()
        schedule(c)
    }

    fun reset(c: Context) {
        prefs(c).edit().clear().commit()
        schedule(c)
    }

    /** Next time a reminder [leadMin] minutes before a bedtime is due, or null. Pure (tested in BedtimeTest). */
    fun nextTrigger(bedtimes: IntArray, leadMin: Int, now: Long): Long? {
        for (d in 0..7) {
            val cal = Calendar.getInstance().apply {
                timeInMillis = now
                add(Calendar.DAY_OF_YEAR, d)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val bed = bedtimes[cal.get(Calendar.DAY_OF_WEEK) - 1]
            if (bed < 0) continue
            cal.set(Calendar.HOUR_OF_DAY, 0)
            cal.set(Calendar.MINUTE, 0)
            cal.add(Calendar.MINUTE, bed - leadMin)
            if (cal.timeInMillis > now) return cal.timeInMillis
        }
        return null
    }

    private fun windIntent(c: Context) = Notif.broadcast(c, ACTION_WIND_DOWN, RequestCodes.BEDTIME_WIND_DOWN)
    private fun bedIntent(c: Context) = Notif.broadcast(c, ACTION_BEDTIME, RequestCodes.BEDTIME)

    fun schedule(c: Context) {
        try {
            Notif.unschedule(c, windIntent(c))
            Notif.unschedule(c, bedIntent(c))
            val cfg = config(c)
            if (!cfg.enabled) return
            val now = System.currentTimeMillis()
            if (cfg.windDown) nextTrigger(cfg.bedtimes, cfg.windDownMin, now)?.let { Notif.scheduleSoft(c, windIntent(c), it) }
            if (cfg.remind) nextTrigger(cfg.bedtimes, 0, now)?.let { Notif.scheduleSoft(c, bedIntent(c), it) }
        } catch (e: Exception) {
            Log.e(TAG, "schedule failed", e)
        }
    }

    private fun post(c: Context, title: String, text: String) {
        Notif.post(
            c, NotifIds.BEDTIME,
            NotificationCompat.Builder(c, Notif.CH_BEDTIME)
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle(title)
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setContentIntent(Notif.openApp(c, RequestCodes.BEDTIME, TAB_BEDTIME))
                .setAutoCancel(true)
        )
    }

    /** Text about the next alarm for the reminders ("Next alarm 6:30 AM"), or null. */
    private fun nextAlarmText(c: Context): String? {
        val now = System.currentTimeMillis()
        val next = AlarmStore.load(c).mapNotNull { Upcoming.nextRing(it, now) }.minOrNull() ?: return null
        if (next - now > 20 * 3600 * 1000L) return null
        return "Next alarm " + Notif.time(c, next)
    }

    fun onAction(c: Context, action: String, @Suppress("UNUSED_PARAMETER") intent: Intent): Boolean {
        when (action) {
            ACTION_WIND_DOWN -> {
                val cfg = config(c)
                post(c, "Time to wind down", listOfNotNull(
                    "Bedtime in ${cfg.windDownMin} min. Dim the lights, put the phone away soon.",
                    nextAlarmText(c),
                ).joinToString("\n"))
            }
            ACTION_BEDTIME -> post(c, "It's bedtime", listOfNotNull(
                "Sleeping now keeps tomorrow's morning easy.",
                nextAlarmText(c),
            ).joinToString("\n"))
            else -> return false
        }
        schedule(c)
        return true
    }
}
