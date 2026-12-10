package app.firstring.alarm

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Calendar

/**
 * Append-only history of what happened to each alarm ring (for the Stats tab).
 * One JSON object per line in filesDir/ring_log.jsonl (covered by Android Auto Backup).
 *
 * Event: t (ms), type (ring | snooze | off | auto | wakeok), a (alarm id), g (group id),
 * run (start of this run/morning, ms), single (bool), snz (ring came from a snooze), min (snooze minutes),
 * rc (ring came from an unanswered wake-up check). auto = rang unanswered until auto-silence;
 * wakeok = "I'm up" on the wake-up check.
 * Timer and test alarms are never logged. Logging must never break ringing: every call swallows errors.
 */
object RingLog {
    private const val FILE = "ring_log.jsonl"
    private const val TAG = "RingLog"
    private const val KEEP_MS = 400L * 24 * 3600 * 1000
    private const val TRIM_PREF = "ring_log_trim"

    private fun file(c: Context) = File(c.filesDir, FILE)

    private fun loggable(alarmId: Int) = AlarmScheduler.isUserAlarm(alarmId)

    /**
     * Start of the run this alarm belongs to: the latest occurrence of its h:m (at or before now + 1 min),
     * minus its offset inside the group. Snoozed rings map back to the same run.
     */
    fun runStart(g: AlarmStore.Group, a: AlarmStore.Alarm, now: Long = System.currentTimeMillis()): Long {
        val cal = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, a.hour)
            set(Calendar.MINUTE, a.minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis > now + 60_000) add(Calendar.DAY_OF_YEAR, -1)
        }
        return cal.timeInMillis - g.offsetOf(a) * 60_000L
    }

    fun log(c: Context, type: String, alarmId: Int, extra: (JSONObject) -> Unit = {}) {
        if (!loggable(alarmId)) return
        try {
            val g = AlarmStore.findByAlarmId(c, alarmId) ?: return
            val a = g.alarms.first { it.id == alarmId }
            val now = System.currentTimeMillis()
            val o = JSONObject().apply {
                put("t", now)
                put("type", type)
                put("a", alarmId)
                put("g", g.id)
                put("run", runStart(g, a, now))
                put("single", g.single || g.alarms.size == 1)
                extra(this)
            }
            synchronized(this) {
                file(c).appendText(o.toString() + "\n")
                trimIfDue(c, now)
            }
            MainActivity.notifyStatsChanged()
        } catch (e: Exception) {
            Log.e(TAG, "log $type failed", e)
        }
    }

    /** Events newer than [since] as a JSON array string. */
    fun readJson(c: Context, since: Long): String {
        val arr = JSONArray()
        try {
            synchronized(this) {
                val f = file(c)
                if (f.exists()) f.forEachLine { line ->
                    try {
                        val o = JSONObject(line)
                        if (o.optLong("t") >= since) arr.put(o)
                    } catch (_: Exception) {} // skip a broken line
                }
            }
        } catch (e: Exception) {
            Log.e(TAG, "read failed", e)
        }
        return arr.toString()
    }

    /**
     * What the ring / "Good morning" screen needs about the run [alarmId] belongs to.
     * [snoozes] = snoozes so far in this run (snooze limit); [runStart] = when this run/morning started
     * ringing (the series start, or the single alarm time).
     */
    data class RunInfo(val single: Boolean, val snoozes: Int, val runStart: Long)

    /**
     * Run info for the alarm being turned off, or null for timer / test / unknown alarms.
     * Reads only the tail of the log (a run's events are always recent), so it's cheap on the main thread.
     */
    fun runInfo(c: Context, alarmId: Int): RunInfo? {
        if (!loggable(alarmId)) return null
        return try {
            val g = AlarmStore.findByAlarmId(c, alarmId) ?: return null
            val a = g.alarms.first { it.id == alarmId }
            val run = runStart(g, a)
            var snoozes = 0
            synchronized(this) {
                val f = file(c)
                if (f.exists()) java.io.RandomAccessFile(f, "r").use { raf ->
                    val from = maxOf(0L, raf.length() - 16 * 1024)
                    val bytes = ByteArray((raf.length() - from).toInt())
                    raf.seek(from)
                    raf.readFully(bytes)
                    String(bytes).lineSequence().forEach { line ->
                        try {
                            val o = JSONObject(line)
                            if (o.optString("type") == "snooze" && o.optInt("g") == g.id && o.optLong("run") == run) snoozes++
                        } catch (_: Exception) {} // partial first line of the tail, or a broken line
                    }
                }
            }
            RunInfo(g.single || g.alarms.size == 1, snoozes, run)
        } catch (e: Exception) {
            Log.e(TAG, "runInfo failed", e)
            null
        }
    }

    // ---- streak cache: Dart's stats engine writes "yyyy-MM-dd" -> streak if that day ends clean ----
    private const val STREAK_PREF = "streak_cache"

    fun saveStreakCache(c: Context, json: String) {
        c.getSharedPreferences(STREAK_PREF, Context.MODE_PRIVATE).edit().putString("json", json).apply()
    }

    /** Streak to show if today ends clean, or null if the app hasn't computed it for today. */
    fun streakIfCleanToday(c: Context): Int? = try {
        val json = c.getSharedPreferences(STREAK_PREF, Context.MODE_PRIVATE).getString("json", null)
        val key = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
        json?.let { JSONObject(it) }?.takeIf { it.has(key) }?.getInt(key)
    } catch (_: Exception) { null }

    /** Once a day drop events older than ~13 months. */
    private fun trimIfDue(c: Context, now: Long) {
        val p = c.getSharedPreferences(TRIM_PREF, Context.MODE_PRIVATE)
        if (now - p.getLong("last", 0) < 24 * 3600 * 1000L) return
        p.edit().putLong("last", now).apply()
        val f = file(c)
        if (!f.exists()) return
        val keep = f.readLines().filter { line ->
            try { JSONObject(line).optLong("t") >= now - KEEP_MS } catch (_: Exception) { false }
        }
        f.writeText(if (keep.isEmpty()) "" else keep.joinToString("\n", postfix = "\n"))
    }
}
