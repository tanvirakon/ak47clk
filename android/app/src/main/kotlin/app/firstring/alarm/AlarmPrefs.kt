package app.firstring.alarm

import android.content.Context
import org.json.JSONObject

/**
 * Settings > Alarm defaults: values copied into every NEW alarm (each alarm keeps its own copy),
 * plus app-wide ring behaviour (auto-silence, upcoming notice).
 * The default tone and vibration stay in [RingtoneStore] (they also apply to the timer).
 */
object AlarmPrefs {
    private const val PREFS = "alarm_defaults"

    data class Defaults(
        val snoozeMin: Int = 10,
        val maxSnoozes: Int = 0, // 0 = unlimited
        val fadeInSec: Int = 0,
        val volume: Int? = null, // null = phone's alarm volume
        /** A ring nobody answers stops after this many minutes (0 = never) and posts a "missed" notice. */
        val autoSilenceMin: Int = 10,
        /** Notice with "Skip" this many minutes before an alarm (0 = off). */
        val upcomingMin: Int = 30,
    )

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun get(c: Context): Defaults {
        val p = prefs(c)
        val d = Defaults()
        return Defaults(
            snoozeMin = p.getInt("snoozeMin", d.snoozeMin),
            maxSnoozes = p.getInt("maxSnoozes", d.maxSnoozes),
            fadeInSec = p.getInt("fadeInSec", d.fadeInSec),
            volume = if (p.contains("volume")) p.getInt("volume", 100) else null,
            autoSilenceMin = p.getInt("autoSilenceMin", d.autoSilenceMin),
            upcomingMin = p.getInt("upcomingMin", d.upcomingMin),
        )
    }

    fun toJson(d: Defaults): String = JSONObject().apply {
        put("snoozeMin", d.snoozeMin)
        put("maxSnoozes", d.maxSnoozes)
        put("fadeInSec", d.fadeInSec)
        d.volume?.let { put("volume", it) }
        put("autoSilenceMin", d.autoSilenceMin)
        put("upcomingMin", d.upcomingMin)
    }.toString()

    /** Saves the keys present in [json] (values clamped to sane ranges). */
    fun set(c: Context, json: String) {
        val o = JSONObject(json)
        val e = prefs(c).edit()
        if (o.has("snoozeMin")) e.putInt("snoozeMin", o.getInt("snoozeMin").coerceIn(1, 60))
        if (o.has("maxSnoozes")) e.putInt("maxSnoozes", o.getInt("maxSnoozes").coerceIn(0, 10))
        if (o.has("fadeInSec")) e.putInt("fadeInSec", o.getInt("fadeInSec").coerceIn(0, 600))
        if (o.has("volume")) {
            if (o.isNull("volume")) e.remove("volume") else e.putInt("volume", o.getInt("volume").coerceIn(1, 100))
        }
        if (o.has("autoSilenceMin")) e.putInt("autoSilenceMin", o.getInt("autoSilenceMin").coerceIn(0, 60))
        if (o.has("upcomingMin")) e.putInt("upcomingMin", o.getInt("upcomingMin").coerceIn(0, 240))
        e.apply()
    }

    fun reset(c: Context) = prefs(c).edit().clear().apply()
}
