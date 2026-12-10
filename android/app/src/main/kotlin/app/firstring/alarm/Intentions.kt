package app.firstring.alarm

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * Today's plan ("morning intention"): one main thing + up to 2 small ones per day.
 * Asked on the good-morning screen, shown on the Alarm tab, checked at midday (only if the main thing
 * isn't done) and at night (Done / Not today / Move to tomorrow). History feeds the Stats tab.
 *
 * Stored in filesDir/intentions.json: { "yyyy-MM-dd": {main:{t,d}, extras:[{t,d}], status, carried, set} },
 * status = "open" | "done" | "skipped". Kept 400 days. Every read-change-write is @Synchronized.
 */
object Intentions {
    private const val FILE = "intentions.json"
    private const val PREFS = "intention_prefs"
    private const val KEEP_DAYS = 400
    private const val TAG = "Intentions"

    const val ACTION_MIDDAY = "app.firstring.alarm.INTENT_MIDDAY"
    const val ACTION_NIGHT = "app.firstring.alarm.INTENT_NIGHT"
    const val ACTION_DONE = "app.firstring.alarm.INTENT_DONE"
    const val ACTION_SKIP = "app.firstring.alarm.INTENT_SKIP"
    const val ACTION_CARRY = "app.firstring.alarm.INTENT_CARRY"
    private const val EXTRA_DAY = "DAY"

    /** Alarm tab index in the app (for "open app" taps). */
    private const val TAB_ALARM = 0

    data class Settings(val enabled: Boolean = true, val middayMin: Int = 13 * 60, val nightMin: Int = 21 * 60 + 30)

    // ---------------- settings ----------------

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun settings(c: Context): Settings {
        val p = prefs(c)
        val d = Settings()
        return Settings(
            enabled = p.getBoolean("enabled", d.enabled),
            middayMin = p.getInt("middayMin", d.middayMin),
            nightMin = p.getInt("nightMin", d.nightMin),
        )
    }

    fun settingsJson(c: Context): String = settings(c).let {
        JSONObject().put("enabled", it.enabled).put("middayMin", it.middayMin).put("nightMin", it.nightMin).toString()
    }

    fun setSettings(c: Context, json: String) {
        val o = JSONObject(json)
        val e = prefs(c).edit()
        if (o.has("enabled")) e.putBoolean("enabled", o.getBoolean("enabled"))
        if (o.has("middayMin")) e.putInt("middayMin", o.getInt("middayMin").coerceIn(0, 1439))
        if (o.has("nightMin")) e.putInt("nightMin", o.getInt("nightMin").coerceIn(0, 1439))
        e.commit()
        scheduleAll(c)
    }

    fun resetSettings(c: Context) {
        prefs(c).edit().clear().commit()
        scheduleAll(c)
    }

    // ---------------- store ----------------

    fun dayKey(t: Long = System.currentTimeMillis()): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(java.util.Date(t))

    private fun tomorrowKey(): String = dayKey(Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 1) }.timeInMillis)

    private fun file(c: Context) = File(c.filesDir, FILE)

    @Synchronized
    private fun load(c: Context): JSONObject = try {
        val f = file(c)
        if (f.exists()) JSONObject(f.readText()) else JSONObject()
    } catch (e: Exception) {
        Log.e(TAG, "Corrupt intentions file, starting empty", e)
        JSONObject()
    }

    @Synchronized
    private fun save(c: Context, all: JSONObject) {
        // Drop days older than KEEP_DAYS (keys sort as dates).
        val cutoff = dayKey(System.currentTimeMillis() - KEEP_DAYS * 24L * 3600 * 1000)
        all.keys().asSequence().toList().filter { it < cutoff }.forEach { all.remove(it) }
        val tmp = File(c.filesDir, "$FILE.tmp")
        tmp.writeText(all.toString())
        if (!tmp.renameTo(file(c))) { file(c).writeText(all.toString()); tmp.delete() }
    }

    private fun changed() {
        MainActivity.notifyIntentionChanged()
        MainActivity.notifyStatsChanged()
    }

    fun hasPlanToday(c: Context): Boolean = load(c).optJSONObject(dayKey())?.optJSONObject("main") != null

    private fun item(text: String, done: Boolean = false) = JSONObject().put("t", text.trim().take(80)).put("d", done)

    /** Save (replace) a day's plan. Done flags are kept for items whose text didn't change. */
    @Synchronized
    fun savePlan(c: Context, main: String, extras: List<String>, day: String = dayKey()) {
        if (main.isBlank()) return
        val all = load(c)
        val old = all.optJSONObject(day)
        fun wasDone(text: String): Boolean {
            if (old == null) return false
            old.optJSONObject("main")?.let { if (it.optString("t") == text.trim()) return it.optBoolean("d") }
            val ex = old.optJSONArray("extras") ?: return false
            for (i in 0 until ex.length()) ex.optJSONObject(i)?.let { if (it.optString("t") == text.trim()) return it.optBoolean("d") }
            return false
        }
        val mainItem = item(main, wasDone(main))
        val o = JSONObject()
            .put("main", mainItem)
            .put("extras", JSONArray().apply { extras.filter { it.isNotBlank() }.take(2).forEach { put(item(it, wasDone(it))) } })
            .put("status", if (mainItem.optBoolean("d")) "done" else "open")
            .put("carried", old?.optBoolean("carried") ?: false)
            .put("set", old?.optLong("set")?.takeIf { it > 0 } ?: System.currentTimeMillis())
        all.put(day, o)
        save(c, all)
        Notif.cancel(c, NotifIds.INTENTION)
        changed()
    }

    /** Tick / untick: [index] 0 = main thing, 1..2 = extras. The main thing done closes the day as "done". */
    @Synchronized
    fun setDone(c: Context, day: String, index: Int, done: Boolean) {
        val all = load(c)
        val o = all.optJSONObject(day) ?: return
        val it = if (index == 0) o.optJSONObject("main") else o.optJSONArray("extras")?.optJSONObject(index - 1)
        it?.put("d", done) ?: return
        if (index == 0) o.put("status", if (done) "done" else "open")
        all.put(day, o)
        save(c, all)
        if (index == 0 && done && day == dayKey()) Notif.cancel(c, NotifIds.INTENTION)
        changed()
    }

    /** Night check-in "Not today": the day is closed without the main thing (no shame, just honest stats). */
    @Synchronized
    fun skip(c: Context, day: String) {
        val all = load(c)
        val o = all.optJSONObject(day) ?: return
        if (o.optString("status") != "done") o.put("status", "skipped")
        all.put(day, o)
        save(c, all)
        changed()
    }

    /** "Move to tomorrow": unfinished items become tomorrow's plan (if tomorrow has none yet). */
    @Synchronized
    fun carryOver(c: Context, day: String) {
        val all = load(c)
        val o = all.optJSONObject(day) ?: return
        val tomorrow = tomorrowKey()
        val open = mutableListOf<String>()
        o.optJSONObject("main")?.takeIf { !it.optBoolean("d") }?.let { open.add(it.optString("t")) }
        o.optJSONArray("extras")?.let { ex ->
            for (i in 0 until ex.length()) ex.optJSONObject(i)?.takeIf { !it.optBoolean("d") }?.let { open.add(it.optString("t")) }
        }
        if (o.optString("status") != "done") o.put("status", "skipped")
        o.put("carried", true)
        all.put(day, o)
        if (open.isNotEmpty() && all.optJSONObject(tomorrow) == null) {
            all.put(tomorrow, JSONObject()
                .put("main", item(open[0]))
                .put("extras", JSONArray().apply { open.drop(1).take(2).forEach { put(item(it)) } })
                .put("status", "open")
                .put("carried", false)
                .put("from", day)
                .put("set", System.currentTimeMillis()))
        }
        save(c, all)
        changed()
    }

    /** Delete a day's plan (edit sheet "Clear"). */
    @Synchronized
    fun clear(c: Context, day: String) {
        val all = load(c)
        all.remove(day)
        save(c, all)
        changed()
    }

    /** Days on or after [sinceDay] (yyyy-MM-dd) as a JSON object string, for the app. */
    fun json(c: Context, sinceDay: String): String {
        val all = load(c)
        val out = JSONObject()
        all.keys().forEach { k -> if (k >= sinceDay) out.put(k, all.get(k)) }
        return out.toString()
    }

    // ---------------- notifications ----------------

    private fun at(minuteOfDay: Int, now: Long): Long = Calendar.getInstance().apply {
        timeInMillis = now
        set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
        set(Calendar.MINUTE, minuteOfDay % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
        if (timeInMillis <= now) add(Calendar.DAY_OF_YEAR, 1)
    }.timeInMillis

    private fun middayIntent(c: Context) = Notif.broadcast(c, ACTION_MIDDAY, RequestCodes.INTENTION_MIDDAY)
    private fun nightIntent(c: Context) = Notif.broadcast(c, ACTION_NIGHT, RequestCodes.INTENTION_NIGHT)

    /** Plan the next midday + night check-ins (or cancel them when turned off). */
    fun scheduleAll(c: Context) {
        try {
            Notif.unschedule(c, middayIntent(c))
            Notif.unschedule(c, nightIntent(c))
            val s = settings(c)
            if (!s.enabled) return
            val now = System.currentTimeMillis()
            Notif.scheduleSoft(c, middayIntent(c), at(s.middayMin, now))
            Notif.scheduleSoft(c, nightIntent(c), at(s.nightMin, now))
        } catch (e: Exception) {
            Log.e(TAG, "scheduleAll failed", e)
        }
    }

    private fun mainText(o: JSONObject?) = o?.optJSONObject("main")?.optString("t")?.ifEmpty { null }

    private fun action(c: Context, act: String, code: Int, day: String) =
        Notif.broadcast(c, act, code) { putExtra(EXTRA_DAY, day) }

    private fun onMidday(c: Context) {
        val day = dayKey()
        val o = load(c).optJSONObject(day)
        val main = mainText(o)
        if (settings(c).enabled && main != null && o?.optString("status") == "open") {
            Notif.post(
                c, NotifIds.INTENTION,
                NotificationCompat.Builder(c, Notif.CH_INTENTION)
                    .setSmallIcon(R.drawable.ic_stat_brand)
                    .setContentTitle("You planned: $main")
                    .setContentText("Done yet? Half the day is still yours.")
                    .setStyle(NotificationCompat.BigTextStyle().bigText("Done yet? Half the day is still yours."))
                    .setContentIntent(Notif.openApp(c, RequestCodes.INTENTION_MIDDAY, TAB_ALARM))
                    .addAction(R.drawable.ic_n_flag, "Done", action(c, ACTION_DONE, RequestCodes.INTENTION_MIDDAY + 50, day))
                    .setAutoCancel(true)
            )
        }
        scheduleAll(c)
    }

    private fun onNight(c: Context) {
        val day = dayKey()
        val o = load(c).optJSONObject(day)
        val main = mainText(o)
        if (settings(c).enabled && main != null && o?.optString("status") == "open") {
            Notif.post(
                c, NotifIds.INTENTION,
                NotificationCompat.Builder(c, Notif.CH_INTENTION)
                    .setSmallIcon(R.drawable.ic_stat_brand)
                    .setContentTitle("Did you get it done?")
                    .setContentText(main)
                    .setContentIntent(Notif.openApp(c, RequestCodes.INTENTION_NIGHT, TAB_ALARM))
                    .addAction(R.drawable.ic_n_flag, "Done", action(c, ACTION_DONE, RequestCodes.INTENTION_NIGHT + 50, day))
                    .addAction(R.drawable.ic_n_close, "Not today", action(c, ACTION_SKIP, RequestCodes.INTENTION_NIGHT + 51, day))
                    .addAction(R.drawable.ic_n_play, "Tomorrow", action(c, ACTION_CARRY, RequestCodes.INTENTION_NIGHT + 52, day))
                    .setAutoCancel(true)
            )
        }
        scheduleAll(c)
    }

    /** Good-morning "Later": a quiet reminder in the shade to plan the day in the app. */
    fun remindToPlan(c: Context) {
        Notif.post(
            c, NotifIds.INTENTION,
            NotificationCompat.Builder(c, Notif.CH_INTENTION)
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle("Plan your day")
                .setContentText("What's the one thing you'll get done today?")
                .setContentIntent(Notif.openApp(c, RequestCodes.INTENTION_LATER, TAB_ALARM))
                .setSilent(true)
                .setAutoCancel(true)
        )
    }

    /** ReminderReceiver hook. Returns true if [action] was one of ours. */
    fun onAction(c: Context, action: String, intent: Intent): Boolean {
        val day = intent.getStringExtra(EXTRA_DAY) ?: dayKey()
        when (action) {
            ACTION_MIDDAY -> onMidday(c)
            ACTION_NIGHT -> onNight(c)
            ACTION_DONE -> { setDone(c, day, 0, true); Notif.cancel(c, NotifIds.INTENTION) }
            ACTION_SKIP -> { skip(c, day); Notif.cancel(c, NotifIds.INTENTION) }
            ACTION_CARRY -> { carryOver(c, day); Notif.cancel(c, NotifIds.INTENTION) }
            else -> return false
        }
        return true
    }
}
