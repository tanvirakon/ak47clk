package com.example.ak47clk

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/** Alarm tone + vibration, shared by AlarmService (normal path) and AlarmActivity (when the service isn't running). */
object RingPlayer {
    private const val TAG = "RingPlayer"
    private val PATTERN = longArrayOf(0, 500, 500) // 0 ms delay, 500 on, 500 off, repeat

    /** Looping chosen alarm tone on the ALARM stream; falls back to the system default. Null if both fail. */
    fun startTone(c: Context): MediaPlayer? = try {
        build(c, RingtoneStore.uriToPlay(c))
    } catch (e: Exception) {
        Log.e(TAG, "Chosen ringtone failed, using default", e)
        try { build(c, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)) } catch (e2: Exception) {
            Log.e(TAG, "Default alarm sound failed too", e2)
            null
        }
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
            p.setVolume(1.0f, 1.0f)
            p.prepare()
            p.start()
            return p
        } catch (e: Exception) {
            p.release()
            throw e
        }
    }

    /** Stop and release; safe to call with null or an already-stopped player. */
    fun stop(p: MediaPlayer?) {
        try { p?.stop() } catch (_: Exception) {}
        try { p?.release() } catch (_: Exception) {}
    }

    /** Start the repeating vibration; returns the vibrator so the caller can cancel it. */
    fun startVibration(c: Context): Vibrator? = try {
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
}
