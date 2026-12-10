package app.firstring.alarm

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Vibrator
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import java.util.Calendar

/**
 * Foreground service that rings: tone (or video fallback), vibration, full-screen notification,
 * then launches [AlarmActivity]. A new ring while one is active replaces it cleanly.
 */
class AlarmService : Service() {
    companion object {
        const val ALARM_CHANNEL_ID = "alarm_fullscreen_v2"
        /** Shared with AlarmActivity, which swaps in a quiet notification under the same id. */
        const val NOTIF_ID = NotifIds.RINGING
        private const val TAG = "AlarmService"
        private const val VIDEO_FALLBACK_MS = 4000L

        @Volatile
        private var instance: AlarmService? = null

        fun getInstance(): AlarmService? = instance

        /**
         * Stop ringing [alarmId]. Ignored if the service has moved on to a different ring meanwhile
         * (so turning off one alarm can never silence the next one).
         */
        fun requestStop(alarmId: Int) {
            instance?.let { if (it.currentId == alarmId) it.stopAlarm() }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var tone: RingPlayer.Tone? = null
    private var vibrator: Vibrator? = null
    private var loud = false

    /** What the current ring does (tone, fade, loud mode, snooze, wake-up tasks...). */
    var spec: RingSpec? = null
        private set

    /** The current ring comes from a failed wake-up check. */
    var recheck = false
        private set
    private var audioFocusRequest: AudioFocusRequest? = null
    private val audioManager by lazy { getSystemService(AUDIO_SERVICE) as AudioManager }
    private val handler = Handler(Looper.getMainLooper())
    private var isStopped = true
    private var lastStartId = 0
    private var currentId = -1
    private var currentTime = 0 to 0

    /** Alarm id ringing now, or null once stopped. */
    val ringingId: Int? get() = if (isStopped) null else currentId

    /** hour to minute of the current ring. */
    val ringTime: Pair<Int, Int>? get() = if (isStopped) null else currentTime

    /** Button set to "Silence": sound + vibration stopped, ring screen stays until swiped. */
    @Volatile var silenced = false
        private set

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        val ringId = intent?.getIntExtra(AlarmScheduler.EXTRA_ID, -1) ?: -1
        val hour = intent?.getIntExtra(AlarmScheduler.EXTRA_HOUR, 0) ?: 0
        val minute = intent?.getIntExtra(AlarmScheduler.EXTRA_MINUTE, 0) ?: 0

        val isRecheck = intent?.getBooleanExtra(AlarmScheduler.EXTRA_RECHECK, false) ?: false
        val openScreen = Ringing.openScreenIntent(this, ringId, hour, minute, isRecheck)
        // Store read is quick (prefs are cached in memory); a broken store must still ring with defaults.
        val s = try { RingSpec.of(this, ringId) } catch (e: Exception) {
            Log.e(TAG, "Ring options failed, using defaults", e)
            null
        }

        // Must come first on every start: after startForegroundService(), Android kills the app
        // if startForeground() isn't called within a few seconds.
        startForeground(NOTIF_ID, buildNotification(ringId, hour, minute, openScreen, s?.hasBarriers == true))

        // A new ring (or the same one again): drop whatever was ringing before, then start fresh.
        releaseRing()
        isStopped = false
        silenced = false
        currentId = ringId
        currentTime = hour to minute
        recheck = isRecheck
        spec = s
        MainActivity.notifyRingChanged() // app open? show the "Alarm ringing" banner

        val autoSilenceMin = try { AlarmPrefs.get(this).autoSilenceMin } catch (_: Exception) { 10 }

        // Keeps the CPU (playback) running and wakes the screen on devices that ignore the activity flags.
        @Suppress("DEPRECATION")
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(
            PowerManager.FULL_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
            "FirstRing:AlarmServiceWakeLock"
        ).apply { acquire(((if (autoSilenceMin > 0) autoSilenceMin else 30) + 1) * 60_000L) }

        s?.volume?.let { RingPlayer.raiseVolume(this, it); loud = true }
        requestAudioFocus()
        vibrator = RingPlayer.startVibration(this, s?.vibrate ?: RingtoneStore.vibrate(this))

        // Nobody answers: stop after N minutes, say so in a "Missed alarm" notice (the ring can't go on forever).
        if (autoSilenceMin > 0) {
            handler.postDelayed({ autoSilence(ringId, autoSilenceMin) }, autoSilenceMin * 60_000L)
        }
        if (RingtoneStore.isVideoMode(this)) {
            // AlarmActivity plays the video + its audio. Safety net: if it hasn't started in 4 s
            // (activity blocked / bad file), ring the tone so the alarm is never silent.
            AlarmActivity.videoStarted = false
            handler.postDelayed({
                if (!isStopped && !silenced && !AlarmActivity.videoStarted) {
                    Log.w(TAG, "Video didn't start, falling back to tone")
                    startAlarmSound()
                }
            }, VIDEO_FALLBACK_MS)
        } else {
            startAlarmSound()
        }

        launchActivity(Ringing.screenIntent(this, ringId, hour, minute, isRecheck))
        return START_NOT_STICKY // never restart after being killed: a dismissed alarm must stay quiet
    }

    /** Auto-silence: the ring nobody turned off. Logged as "auto" (not a clean wake-up), ring screen closed. */
    private fun autoSilence(ringId: Int, minutes: Int) {
        if (isStopped || currentId != ringId) return
        Log.w(TAG, "Ring $ringId unanswered for $minutes min, silencing")
        val (h, m) = currentTime
        RingLog.log(this, "auto", ringId)
        if (AlarmScheduler.isUserAlarm(ringId)) Missed.post(this, ringId, h, m, minutes)
        AlarmActivity.current()?.closeAfterAutoSilence()
        stopAlarm()
        Io.run { try { AlarmStore.deleteIfOneShot(applicationContext, ringId) } catch (_: Exception) {} }
    }

    /** Quiet while a wake-up task is being solved (the ring screen calls this); back up when idle. */
    fun duck(on: Boolean) {
        tone?.duck(on)
    }

    private fun buildNotification(ringId: Int, hour: Int, minute: Int, pi: PendingIntent, barriers: Boolean): Notification {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Old channel played the system default sound on top of our ringtone. Channels are
            // immutable once created, so use a new silent one; MediaPlayer handles all audio.
            nm.deleteNotificationChannel("flutter_alarm_channel")
            nm.createNotificationChannel(
                NotificationChannel(ALARM_CHANNEL_ID, "Alarms", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Ringing alarms"
                    enableVibration(false)
                    setSound(null, null)
                    setBypassDnd(true)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            )
        }
        // If Android blocks the full-screen launch (phone in use, no "Display over other apps"),
        // this pops up as a heads-up instead: say what it is and that a tap opens the ring screen.
        val label = AlarmScheduler.ringLabel(this, ringId)
        val title = if (AlarmScheduler.isUserAlarm(ringId)) "${label ?: "Alarm"} · ${formatTime(hour, minute)}"
            else label ?: "Alarm"
        val b = NotificationCompat.Builder(this, ALARM_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_brand)
            .setContentTitle(title)
            .setContentText(if (barriers) "Tap to open · finish your wake-up task to turn it off" else "Tap to open")
            .setContentIntent(pi)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setFullScreenIntent(pi, true)
            .setAutoCancel(true)
            .setSilent(true)
        // With wake-up tasks there's no shortcut: the only way off is the ring screen.
        if (!barriers) b.addAction(Ringing.offAction(this))
        return b.build()
    }

    /** Launch the ring screen now (works even with another app in front); retry once on failure. */
    private fun launchActivity(alarmIntent: Intent) {
        handler.post {
            try {
                startActivity(alarmIntent)
            } catch (e: Exception) {
                Log.e(TAG, "Failed to start activity, retrying", e)
                handler.postDelayed({
                    try { startActivity(alarmIntent) } catch (e2: Exception) { Log.e(TAG, "Retry failed", e2) }
                }, 1000)
            }
        }
    }

    private fun requestAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (audioFocusRequest != null) return // still held from the previous ring
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAcceptsDelayedFocusGain(false)
                .setWillPauseWhenDucked(false)
                .build()
            audioFocusRequest = req
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(null, AudioManager.STREAM_ALARM, AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    private fun abandonAudioFocus() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(null)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Releasing audio focus failed", e)
        }
    }

    fun silence() {
        silenced = true
        stopToneOnly()
        try { vibrator?.cancel() } catch (_: Exception) {}
    }

    /** Stop service-side tone (used when the video kicks in late, after the fallback tone started). */
    fun stopToneOnly() {
        tone?.stop()
        tone = null
    }

    private fun startAlarmSound() {
        if (tone != null) return
        tone = RingPlayer.startTone(this, spec?.tone, spec?.fadeInSec ?: 0)
    }

    /** Stop tone, vibration, pending callbacks and the wake lock of the current ring. */
    private fun releaseRing() {
        handler.removeCallbacksAndMessages(null)
        stopToneOnly()
        try { vibrator?.cancel() } catch (e: Exception) { Log.e(TAG, "Vibration cancel failed", e) }
        vibrator = null
        try { wakeLock?.takeIf { it.isHeld }?.release() } catch (e: Exception) { Log.e(TAG, "Wake lock release failed", e) }
        wakeLock = null
        if (loud) { RingPlayer.restoreVolume(this); loud = false }
    }

    private fun stopAlarm() {
        if (isStopped) return
        isStopped = true
        releaseRing()
        abandonAudioFocus()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        // With the latest start id: if a new ring was started meanwhile, the service keeps running for it.
        stopSelf(lastStartId)
        MainActivity.notifyRingChanged() // hide the app's "Alarm ringing" banner
    }

    override fun onDestroy() {
        stopAlarm()
        instance = null
        super.onDestroy()
    }

    private fun formatTime(hour: Int, minute: Int): String {
        val cal = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
        }
        return android.text.format.DateFormat.getTimeFormat(this).format(cal.time) // follows 12/24 h setting
    }
}
