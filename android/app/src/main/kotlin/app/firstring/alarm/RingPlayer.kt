package app.firstring.alarm

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/** Pure ring maths (unit-tested in RingMathTest). */
object RingMath {
    /** Volume 0.05..1 after [elapsedMs] of a [fadeMs] fade-in. Squared so it feels even to the ear. */
    fun fadeVolume(elapsedMs: Long, fadeMs: Long): Float {
        if (fadeMs <= 0 || elapsedMs >= fadeMs) return 1f
        val p = (elapsedMs.coerceAtLeast(0).toFloat() / fadeMs)
        return (0.05f + 0.95f * p * p).coerceIn(0.05f, 1f)
    }

    /** Snoozes still allowed: null = unlimited, 0 = none left. [max] 0 = unlimited. */
    fun snoozesLeft(max: Int, used: Int): Int? = if (max <= 0) null else (max - used).coerceAtLeast(0)

    /** Stream volume index for a loud-mode percentage (at least 1). */
    fun loudIndex(percent: Int, maxIndex: Int): Int = ((maxIndex * percent.coerceIn(1, 100) + 99) / 100).coerceIn(1, maxIndex)
}

/** Alarm tone + vibration, shared by AlarmService (normal path) and AlarmActivity (when the service isn't running). */
object RingPlayer {
    private const val TAG = "RingPlayer"
    private val PATTERN = longArrayOf(0, 500, 500) // 0 ms delay, 500 on, 500 off, repeat
    private const val FADE_STEP_MS = 200L

    /**
     * A playing tone. Handles the fade-in ramp and "ducking" (quiet while a wake-up task is being solved).
     * Main thread only.
     */
    class Tone internal constructor(private val player: MediaPlayer, private val fadeMs: Long) {
        private val handler = Handler(Looper.getMainLooper())
        private val started = android.os.SystemClock.elapsedRealtime()
        private var ducked = false
        private var stopped = false

        private val ramp = object : Runnable {
            override fun run() {
                if (stopped) return
                apply()
                if (android.os.SystemClock.elapsedRealtime() - started < fadeMs) handler.postDelayed(this, FADE_STEP_MS)
            }
        }

        init {
            apply()
            if (fadeMs > 0) handler.postDelayed(ramp, FADE_STEP_MS)
        }

        private fun apply() {
            val v = if (ducked) 0.15f else RingMath.fadeVolume(android.os.SystemClock.elapsedRealtime() - started, fadeMs)
            try { player.setVolume(v, v) } catch (_: Exception) {}
        }

        /** Quiet while solving a wake-up task; back to the (faded) level when [on] is false. */
        fun duck(on: Boolean) {
            if (stopped || ducked == on) return
            ducked = on
            apply()
        }

        fun stop() {
            if (stopped) return
            stopped = true
            handler.removeCallbacksAndMessages(null)
            try { player.stop() } catch (_: Exception) {}
            try { player.release() } catch (_: Exception) {}
        }
    }

    /**
     * Looping alarm tone on the ALARM stream: [toneUri] (per-alarm) or the Settings tone, falling back to
     * the system default. Null if every option fails.
     */
    fun startTone(c: Context, toneUri: String? = null, fadeInSec: Int = 0): Tone? {
        val fadeMs = fadeInSec.coerceAtLeast(0) * 1000L
        val chosen = toneUri?.let { runCatching { Uri.parse(it) }.getOrNull() } ?: RingtoneStore.uriToPlay(c)
        for (uri in listOf(chosen, RingtoneStore.uriToPlay(c), RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)).distinct()) {
            try {
                return Tone(build(c, uri), fadeMs)
            } catch (e: Exception) {
                Log.e(TAG, "Tone $uri failed, trying the next one", e)
            }
        }
        return null
    }

    private fun build(c: Context, uri: Uri): MediaPlayer {
        val p = MediaPlayer()
        try {
            p.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    // No FLAG_AUDIBILITY_ENFORCED: on many phones it ignores the alarm volume (always max).
                    .build()
            )
            p.setDataSource(c.applicationContext, uri)
            p.isLooping = true
            p.setVolume(0f, 0f) // Tone sets the real level right after start (fade-in)
            p.prepare()
            p.start()
            return p
        } catch (e: Exception) {
            p.release()
            throw e
        }
    }

    /** Start the repeating vibration; returns the vibrator so the caller can cancel it. Null = no vibration. */
    fun startVibration(c: Context, enabled: Boolean = RingtoneStore.vibrate(c)): Vibrator? = if (!enabled) null else try {
        val v = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (c.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            c.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            v.vibrate(VibrationEffect.createWaveform(PATTERN, 0))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(PATTERN, 0)
        }
        v
    } catch (e: Exception) {
        Log.e(TAG, "Vibration failed", e)
        null
    }

    // ---- loud mode: raise the alarm stream for this ring, put it back afterwards ----
    private const val LOUD_PREFS = "loud_mode"

    /** Raise STREAM_ALARM to [percent]. The original level is saved (survives a crash) until [restoreVolume]. */
    fun raiseVolume(c: Context, percent: Int) {
        try {
            val am = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val p = c.getSharedPreferences(LOUD_PREFS, Context.MODE_PRIVATE)
            // A leftover from a ring that never restored (process killed) is the real original: keep it.
            if (!p.contains("original")) p.edit().putInt("original", am.getStreamVolume(AudioManager.STREAM_ALARM)).commit()
            val max = am.getStreamMaxVolume(AudioManager.STREAM_ALARM)
            am.setStreamVolume(AudioManager.STREAM_ALARM, RingMath.loudIndex(percent, max), 0)
        } catch (e: Exception) {
            Log.e(TAG, "Loud mode failed (DND / policy?)", e)
        }
    }

    fun restoreVolume(c: Context) {
        try {
            val p = c.getSharedPreferences(LOUD_PREFS, Context.MODE_PRIVATE)
            if (!p.contains("original")) return
            val am = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.setStreamVolume(AudioManager.STREAM_ALARM, p.getInt("original", 0), 0)
            p.edit().remove("original").apply()
        } catch (e: Exception) {
            Log.e(TAG, "Restoring alarm volume failed", e)
        }
    }
}
