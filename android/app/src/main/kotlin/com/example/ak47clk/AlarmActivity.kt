package com.example.ak47clk

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.util.Log
import android.os.Vibrator
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

class AlarmActivity : AppCompatActivity() {
    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        
        // Show ON TOP of the lock screen and wake the display - WITHOUT dismissing the keyguard.
        // (Dismissing it forces the PIN/fingerprint prompt, which is exactly what we don't want:
        //  the alarm must be visible and stoppable while the phone stays locked.)
        window.addFlags(
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_FULLSCREEN or
            WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        
        // Use a wake lock to keep the CPU running
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(
            PowerManager.FULL_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "AK47Clock:AlarmWakeLock"
        )
        wakeLock?.acquire(10*60*1000L) // 10 minutes
        
        setContentView(R.layout.activity_alarm)
        volumeControlStream = android.media.AudioManager.STREAM_ALARM // volume keys adjust alarm volume
        
        // Get alarm time
        val hour = intent.getIntExtra(AlarmScheduler.EXTRA_HOUR, 0)
        val minute = intent.getIntExtra(AlarmScheduler.EXTRA_MINUTE, 0)
        
        // Format the time
        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
        }
        findViewById<TextView>(R.id.timeTextView).text =
            SimpleDateFormat("h:mm", Locale.getDefault()).format(calendar.time)
        findViewById<TextView>(R.id.ampmTextView).text =
            SimpleDateFormat("a", Locale.getDefault()).format(calendar.time).uppercase()
        findViewById<TextView>(R.id.dateTextView).text =
            SimpleDateFormat("EEEE, d MMMM", Locale.getDefault()).format(Calendar.getInstance().time)

        // Show the alarm's label (if any) under the date.
        val alarmId = intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1)
        val label = AlarmScheduler.ringLabel(this, alarmId)
        if (!label.isNullOrBlank()) {
            findViewById<TextView>(R.id.labelTextView).apply {
                text = label
                visibility = View.VISIBLE
            }
        }

        ringHour = hour
        ringMinute = minute
        ringAlarmId = alarmId
        currentRef = java.lang.ref.WeakReference(this)
        MainActivity.notifyRingChanged()
        setupSwipeToDismiss()
        registerPowerButton()
        quietServiceNotification()

        if (RingtoneStore.isVideoMode(this)) {
            startVideo()
            if (AlarmService.getInstance() == null) startVibration()
        } else {
            if (!showImage()) startPulse()
            // AlarmService already plays sound + vibration; only play here if it isn't running
            // (otherwise the ringtone plays twice, slightly offset = echo).
            if (AlarmService.getInstance() == null) {
                startAlarmSound()
                startVibration()
            }
        }
    }

    /**
     * singleTop: a second ring (e.g. timer ends while an alarm screen is open) arrives here instead of
     * onCreate. Rebuild the screen for the new ring so the label, snooze and OFF use the right alarm.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1) == ringAlarmId) return
        setIntent(intent)
        recreate()
    }

    companion object {
        /** Set true once the alarm video is actually playing (AlarmService checks this for its tone fallback). */
        @Volatile var videoStarted = false

        private var currentRef: java.lang.ref.WeakReference<AlarmActivity>? = null

        /** The ring screen that's still ringing right now (main thread), or null. Not during the greeting after OFF. */
        fun current(): AlarmActivity? = currentRef?.get()?.takeIf { !it.isFinishing && !it.buttonDone && !it.closing }
    }

    val alarmId get() = ringAlarmId
    val ringTime get() = ringHour to ringMinute

    /**
     * Turned off from outside the screen (app banner, notification button, group switched off in the app).
     * Same as swiping OFF (logged), but no greeting: the user is somewhere else.
     */
    fun turnOffFromOutside() {
        if (buttonDone) return
        buttonDone = true
        dismissAlarm(greet = false)
    }

    // Power-button detection: only while this screen is (or just was) in front, so a screen timeout
    // with the ring screen in the background never snoozes / turns off the alarm by itself.
    private var resumed = false
    private var pausedAt = 0L

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        pausedAt = android.os.SystemClock.elapsedRealtime()
        super.onPause()
    }

    private val powerPressCounts
        get() = resumed || android.os.SystemClock.elapsedRealtime() - pausedAt < 1500 // power press pauses us first

    private var videoPlayer: MediaPlayer? = null
    /** The texture the video player draws into; kept across screen off/on (see startVideo). */
    private var videoTexture: android.graphics.SurfaceTexture? = null
    private var pictureShown = false
    private val PICTURE_TIMEOUT_MS = 3000L

    // ---------------- hardware buttons (Settings > Buttons while ringing) ----------------
    private var ringHour = 0
    private var ringMinute = 0
    private var ringAlarmId = -1
    private var buttonDone = false // turned off / snoozed by a button: ignore further presses
    private var silenced = false
    private var screenOffReceiver: android.content.BroadcastReceiver? = null

    private val canSnooze get() = AlarmScheduler.isUserAlarm(ringAlarmId)

    /** Run the action chosen for a button. Returns false for "nothing" (normal behaviour). */
    private fun runButtonAction(key: String): Boolean {
        val action = ButtonPrefs.get(this, key)
        if (action == ButtonPrefs.NOTHING) return false
        if (buttonDone) return true
        val snooze = ButtonPrefs.snoozeMinutes(action)
        when {
            action == "silence" -> silenceAlarm()
            snooze != null && canSnooze -> { buttonDone = true; snoozeAlarm(snooze) }
            else -> { buttonDone = true; dismissAlarm() } // "off", or snooze on timer/test
        }
        return true
    }

    /** Stop sound + vibration; the screen stays so you can still swipe off / snooze. */
    private fun silenceAlarm() {
        if (silenced) return
        silenced = true
        AlarmService.getInstance()?.silence()
        RingPlayer.stop(mediaPlayer)
        mediaPlayer = null
        try { videoPlayer?.setVolume(0f, 0f) } catch (_: Exception) {}
        vibrator?.cancel()
        findViewById<TextView>(R.id.swipeHint)?.text =
            if (canSnooze) "Silenced · swipe up to turn off · down to snooze" else "Silenced · swipe up to turn off"
    }

    override fun onKeyDown(keyCode: Int, event: android.view.KeyEvent): Boolean {
        val key = when (keyCode) {
            android.view.KeyEvent.KEYCODE_VOLUME_UP -> ButtonPrefs.VOL_UP
            android.view.KeyEvent.KEYCODE_VOLUME_DOWN -> ButtonPrefs.VOL_DOWN
            else -> return super.onKeyDown(keyCode, event)
        }
        if (ButtonPrefs.get(this, key) == ButtonPrefs.NOTHING) return super.onKeyDown(keyCode, event)
        if (event.repeatCount == 0) runButtonAction(key)
        return true // consumed: no volume change
    }

    override fun onKeyUp(keyCode: Int, event: android.view.KeyEvent): Boolean {
        val key = when (keyCode) {
            android.view.KeyEvent.KEYCODE_VOLUME_UP -> ButtonPrefs.VOL_UP
            android.view.KeyEvent.KEYCODE_VOLUME_DOWN -> ButtonPrefs.VOL_DOWN
            else -> return super.onKeyUp(keyCode, event)
        }
        return if (ButtonPrefs.get(this, key) == ButtonPrefs.NOTHING) super.onKeyUp(keyCode, event) else true
    }

    /** Apps can't read the power key, but pressing it turns the screen off -> we catch that. */
    private fun registerPowerButton() {
        if (ButtonPrefs.get(this, ButtonPrefs.POWER) == ButtonPrefs.NOTHING) return
        val r = object : android.content.BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                if (i.action == Intent.ACTION_SCREEN_OFF && powerPressCounts) runButtonAction(ButtonPrefs.POWER)
            }
        }
        try {
            androidx.core.content.ContextCompat.registerReceiver(
                this, r, android.content.IntentFilter(Intent.ACTION_SCREEN_OFF),
                androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED
            )
            screenOffReceiver = r
        } catch (e: Exception) {
            Log.e("AlarmActivity", "Power button receiver failed", e)
        }
    }

    /** Fullscreen, center-cropped, looping video with its audio on the ALARM stream. */
    private fun startVideo() {
        val texture = findViewById<android.view.TextureView>(R.id.videoView)
        texture.visibility = View.VISIBLE
        findViewById<View>(R.id.scrimTop).visibility = View.VISIBLE
        findViewById<View>(R.id.scrimBottom).visibility = View.VISIBLE
        findViewById<View>(R.id.pulseRing1).visibility = View.GONE
        findViewById<View>(R.id.pulseRing2).visibility = View.GONE

        texture.surfaceTextureListener = object : android.view.TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
                // Screen turned off/on, lock screen, or app switched away and back: the view made a new
                // texture. Hand it back the one the player draws into, so the picture never gets lost
                // (switching a playing MediaPlayer to a new surface = sound but black screen on some phones).
                val p = videoPlayer
                if (p != null) {
                    val saved = videoTexture
                    try {
                        if (saved != null && saved !== st) texture.setSurfaceTexture(saved)
                        else p.setSurface(android.view.Surface(st))
                    } catch (e: Exception) {
                        Log.e("AlarmActivity", "Keep video texture failed, re-attaching", e)
                        try {
                            videoTexture = st
                            p.setSurface(android.view.Surface(st))
                            p.seekTo(p.currentPosition) // forces a fresh frame onto the new surface
                        } catch (e2: Exception) { Log.e("AlarmActivity", "Re-attach video failed", e2) }
                    }
                    centerCrop(texture, p.videoWidth, p.videoHeight)
                    return
                }
                videoTexture = st
                try {
                    videoPlayer = MediaPlayer().apply {
                        setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_ALARM)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                                .build()
                        )
                        setDataSource(RingtoneStore.videoFile(this@AlarmActivity).absolutePath)
                        setSurface(android.view.Surface(st))
                        isLooping = true // loops until swiped off
                        setOnVideoSizeChangedListener { _, vw, vh -> centerCrop(texture, vw, vh) }
                        setOnInfoListener { _, what, _ ->
                            if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) pictureShown = true
                            false
                        }
                        setOnPreparedListener {
                            if (silenced) it.setVolume(0f, 0f)
                            it.start()
                            videoStarted = true
                            AlarmService.getInstance()?.stopToneOnly() // in case fallback tone kicked in
                            // Sound but no picture (e.g. AV1 with only a slow software decoder): don't leave
                            // a black screen; keep the video's sound and show the normal ring look.
                            checkPictureLater(texture)
                        }
                        setOnErrorListener { _, what, extra ->
                            Log.e("AlarmActivity", "Video error $what/$extra, falling back to tone")
                            videoFailed()
                            true
                        }
                        prepareAsync()
                    }
                } catch (e: Exception) {
                    Log.e("AlarmActivity", "Video start failed", e)
                    videoFailed()
                }
            }
            override fun onSurfaceTextureSizeChanged(st: android.graphics.SurfaceTexture, w: Int, h: Int) {
                videoPlayer?.let { centerCrop(texture, it.videoWidth, it.videoHeight) }
            }
            override fun onSurfaceTextureDestroyed(st: android.graphics.SurfaceTexture): Boolean {
                // Keep the player's texture alive while it plays (released in onDestroy); reused above.
                if (videoPlayer != null && st === videoTexture) return false
                return true
            }
            override fun onSurfaceTextureUpdated(st: android.graphics.SurfaceTexture) {}
        }
    }

    /** Scale video to fill the screen without stretching (crop the overflow). */
    private fun centerCrop(view: android.view.TextureView, vw: Int, vh: Int) {
        if (vw == 0 || vh == 0 || view.width == 0 || view.height == 0) return
        val w = view.width.toFloat()
        val h = view.height.toFloat()
        val scale = maxOf(w / vw, h / vh)
        val m = android.graphics.Matrix()
        m.setScale(vw * scale / w, vh * scale / h, w / 2, h / 2)
        view.setTransform(m)
    }

    /** Judge only while the screen is in front (screen off / lock screen can delay the first frame). */
    private fun checkPictureLater(v: View) {
        v.postDelayed({
            when {
                pictureShown || videoPlayer == null || isFinishing -> {}
                !resumed -> checkPictureLater(v)
                else -> pictureFailed()
            }
        }, PICTURE_TIMEOUT_MS)
    }

    /** The video plays (sound) but its picture never appeared: normal look, video sound keeps going. */
    private fun pictureFailed() {
        Log.w("AlarmActivity", "Video picture never rendered, showing the normal ring look")
        findViewById<View>(R.id.videoView).visibility = View.GONE
        if (!showImage()) {
            findViewById<View>(R.id.scrimTop).visibility = View.GONE
            findViewById<View>(R.id.scrimBottom).visibility = View.GONE
            findViewById<View>(R.id.pulseRing1).visibility = View.VISIBLE
            findViewById<View>(R.id.pulseRing2).visibility = View.VISIBLE
            startPulse()
        }
    }

    /** Video unusable: back to the normal look + tone (service fallback handles audio if running). */
    private fun videoFailed() {
        try { videoPlayer?.release() } catch (_: Exception) {}
        videoPlayer = null
        findViewById<View>(R.id.videoView).visibility = View.GONE
        findViewById<View>(R.id.scrimTop).visibility = View.GONE
        findViewById<View>(R.id.scrimBottom).visibility = View.GONE
        if (!showImage()) {
            findViewById<View>(R.id.pulseRing1).visibility = View.VISIBLE
            findViewById<View>(R.id.pulseRing2).visibility = View.VISIBLE
            startPulse()
        }
        if (AlarmService.getInstance() == null) startAlarmSound()
    }

    /**
     * Ring screen image (Settings > Ring screen image) as a fullscreen background with the same scrims as video.
     * Returns false if there is none or it can't be loaded (then the normal pulse look is used).
     */
    private fun showImage(): Boolean {
        if (!RingtoneStore.hasImage(this)) return false
        val bmp = try {
            // Saved already downscaled; still sample down on small screens to save memory.
            val f = RingtoneStore.imageFile(this).path
            val b = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            android.graphics.BitmapFactory.decodeFile(f, b)
            val screen = maxOf(resources.displayMetrics.widthPixels, resources.displayMetrics.heightPixels)
            var sample = 1
            while (maxOf(b.outWidth, b.outHeight) / (sample * 2) >= screen) sample *= 2
            android.graphics.BitmapFactory.decodeFile(f, android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (e: Throwable) {
            Log.e("AlarmActivity", "Ring image failed", e)
            null
        } ?: return false
        findViewById<android.widget.ImageView>(R.id.imageView).apply {
            setImageBitmap(bmp)
            visibility = View.VISIBLE
        }
        findViewById<View>(R.id.scrimTop).visibility = View.VISIBLE
        findViewById<View>(R.id.scrimBottom).visibility = View.VISIBLE
        findViewById<View>(R.id.pulseRing1).visibility = View.GONE
        findViewById<View>(R.id.pulseRing2).visibility = View.GONE
        return true
    }
    
    private val pulseAnimators = mutableListOf<android.animation.Animator>()

    /** Two rings expanding + fading, offset by half a cycle. */
    private fun startPulse() {
        listOf(R.id.pulseRing1 to 0L, R.id.pulseRing2 to 1200L).forEach { (id, delay) ->
            val ring = findViewById<View>(id)
            ring.alpha = 0f
            val anim = android.animation.AnimatorSet().apply {
                playTogether(
                    android.animation.ObjectAnimator.ofFloat(ring, View.SCALE_X, 0.85f, 1.5f).apply { repeatCount = android.animation.ValueAnimator.INFINITE },
                    android.animation.ObjectAnimator.ofFloat(ring, View.SCALE_Y, 0.85f, 1.5f).apply { repeatCount = android.animation.ValueAnimator.INFINITE },
                    android.animation.ObjectAnimator.ofFloat(ring, View.ALPHA, 0.7f, 0f).apply { repeatCount = android.animation.ValueAnimator.INFINITE }
                )
                duration = 2400
                startDelay = delay
                interpolator = android.view.animation.DecelerateInterpolator()
            }
            anim.start()
            pulseAnimators.add(anim)
        }
    }

    /**
     * Drag pill up past threshold -> OFF. Drag it down onto a target -> snooze 5 / 10 / 15 min
     * (target nearest the finger). Otherwise spring back. Timer has no snooze.
     */
    @android.annotation.SuppressLint("ClickableViewAccessibility")
    private fun setupSwipeToDismiss() {
        val pill = findViewById<View>(R.id.dismissPill)
        val hint = findViewById<TextView>(R.id.swipeHint)
        val row = findViewById<View>(R.id.snoozeRow)
        val targets = listOf(R.id.snooze5 to 5, R.id.snooze10 to 10, R.id.snooze15 to 15)
            .map { (id, min) -> findViewById<View>(id) to min }
        if (!canSnooze) {
            row.visibility = View.GONE
            hint.text = "Swipe up to turn off"
        }
        val density = resources.displayMetrics.density
        val threshold = 160 * density
        val snoozeThreshold = 80 * density
        var startX = 0f
        var startY = 0f
        var done = false
        var picked: Pair<View, Int>? = null

        fun nearest(rawX: Float) = targets.minByOrNull { (t, _) ->
            val loc = IntArray(2).also { t.getLocationOnScreen(it) }
            kotlin.math.abs(loc[0] + t.width / 2f - rawX)
        }

        fun highlight(p: Pair<View, Int>?) {
            if (p?.first == picked?.first) return
            picked = p
            if (p != null) pill.performHapticFeedback(android.view.HapticFeedbackConstants.VIRTUAL_KEY)
            targets.forEach { (t, _) ->
                val on = t == p?.first
                t.animate().scaleX(if (on) 1.18f else 1f).scaleY(if (on) 1.18f else 1f)
                    .alpha(if (on || p == null) 1f else 0.5f).setDuration(120).start()
            }
        }

        fun springBack() {
            pill.animate().translationX(0f).translationY(0f).alpha(1f).setDuration(200).start()
            hint.animate().alpha(1f).setDuration(200).start()
            row.animate().alpha(0.45f).setDuration(200).start()
            highlight(null)
        }

        pill.setOnTouchListener { v, e ->
            when (e.actionMasked) {
                android.view.MotionEvent.ACTION_DOWN -> { startX = e.rawX; startY = e.rawY; true }
                android.view.MotionEvent.ACTION_MOVE -> {
                    val dy = e.rawY - startY
                    if (dy <= 0 || !canSnooze) {
                        // Up = OFF
                        v.translationX = 0f
                        v.translationY = dy.coerceAtMost(0f)
                        val p = (-v.translationY / threshold).coerceIn(0f, 1f)
                        v.alpha = 1f - 0.5f * p
                        hint.alpha = 1f - p
                        row.alpha = 0.45f * (1f - p)
                        highlight(null)
                    } else {
                        // Down = snooze; pill follows the finger toward a target
                        v.translationX = e.rawX - startX
                        v.translationY = dy
                        val p = (dy / snoozeThreshold).coerceIn(0f, 1f)
                        hint.alpha = 1f - p
                        row.alpha = 0.45f + 0.55f * p
                        highlight(if (dy >= snoozeThreshold * 0.5f) nearest(e.rawX) else null)
                    }
                    true
                }
                android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> {
                    val target = picked
                    if (!done && -v.translationY >= threshold) {
                        done = true
                        v.animate().translationY(-threshold * 2).alpha(0f).setDuration(150)
                            .withEndAction { dismissAlarm() }.start()
                    } else if (!done && canSnooze && target != null && v.translationY >= snoozeThreshold) {
                        done = true
                        v.animate().alpha(0f).setDuration(150)
                            .withEndAction { snoozeAlarm(target.second) }.start()
                    } else {
                        springBack()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun snoozeAlarm(minutes: Int) {
        try {
            AlarmScheduler.snooze(this, ringAlarmId, minutes)
            android.widget.Toast.makeText(this, "Snoozed for $minutes min", android.widget.Toast.LENGTH_SHORT).show()
        } catch (e: Exception) {
            Log.e("AlarmActivity", "Snooze failed", e)
        }
        RingLog.log(this, "snooze", ringAlarmId) { it.put("min", minutes) }
        dismissAlarm(log = false)
    }

    /** Replace the heads-up notification with a silent one so it doesn't cover the screen. */
    private fun quietServiceNotification() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                nm.createNotificationChannel(
                    android.app.NotificationChannel("alarm_ongoing", "Ringing alarm", android.app.NotificationManager.IMPORTANCE_LOW)
                )
            }
            val n = androidx.core.app.NotificationCompat.Builder(this, "alarm_ongoing")
                .setSmallIcon(R.mipmap.launcher_icon)
                .setContentTitle("Alarm ringing")
                .setContentText("Tap to open")
                // Way back to this screen after leaving it (it's hidden from Recents), or turn it off from here.
                .setContentIntent(Ringing.openScreenIntent(this, ringAlarmId, ringHour, ringMinute))
                .addAction(Ringing.offAction(this))
                .setOngoing(true)
                .setSilent(true)
                .build()
            if (AlarmService.getInstance() != null) nm.notify(AlarmService.NOTIF_ID, n)
        } catch (e: Exception) {
            Log.e("AlarmActivity", "quietServiceNotification failed", e)
        }
    }

    private fun startAlarmSound() {
        mediaPlayer = RingPlayer.startTone(this)
    }

    private fun startVibration() {
        vibrator = RingPlayer.startVibration(this)
    }

    /**
     * Off (or the end of a snooze). Repeating / later alarms are already scheduled by AlarmStore.onFired,
     * so nothing is cancelled in AlarmManager here: just stop the ringing and close.
     */
    private fun dismissAlarm(log: Boolean = true, greet: Boolean = log) {
        Log.d("AlarmActivity", "Dismissing alarm $ringAlarmId ($ringHour:$ringMinute)")
        buttonDone = true // the greeting may stay a moment: hardware buttons must not turn it off twice
        if (log) RingLog.log(this, "off", ringAlarmId)

        // Stop the service's tone/vibration right now (only if it's still ringing THIS alarm), then local sound/video.
        AlarmService.requestStop(ringAlarmId)
        stopAlarm()

        if (greet) showGreetingThenFinish() else finish()
    }

    private var closing = false

    /**
     * A moment of reward right after getting up: "Good morning" + an always-positive line, then close.
     * Sound is already off; tapping closes it at once. Timer / test alarms just close.
     */
    private fun showGreetingThenFinish() {
        val info = RingLog.runInfo(this, ringAlarmId)
        val overlay = findViewById<View>(R.id.greetingOverlay)
        if (info == null || overlay == null) { finish(); return }

        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        findViewById<TextView>(R.id.greetingTitle).text = when (hour) {
            in 4..11 -> "Good morning"
            in 12..16 -> "Good afternoon"
            else -> "Good evening"
        }
        findViewById<TextView>(R.id.greetingSub).text = when {
            !info.single -> "Turn the series off in the app\nto make it a clean morning"
            info.snoozed -> "You're up. Have a good day"
            else -> "Up on the first ring"
        }

        // Bottom stats row: alarm time · up at · streak (only when this morning keeps it going; always positive).
        val timeFmt = android.text.format.DateFormat.getTimeFormat(this)
        findViewById<TextView>(R.id.greetAlarm).text = timeFmt.format(java.util.Date(info.runStart))
        findViewById<TextView>(R.id.greetUp).text = timeFmt.format(java.util.Date())
        val streak = if (info.single && !info.snoozed) RingLog.streakIfCleanToday(this)?.takeIf { it > 0 } else null
        if (streak != null) {
            findViewById<TextView>(R.id.greetStreak).text = if (streak == 1) "1 day" else "$streak days"
        } else {
            findViewById<View>(R.id.greetStreakCol).visibility = View.GONE
        }

        fun close() {
            if (closing) return
            closing = true
            finish()
        }
        overlay.setOnClickListener { close() }
        overlay.visibility = View.VISIBLE
        overlay.animate().alpha(1f).setDuration(220).start()
        overlay.postDelayed({ close() }, 2600) // a little longer than before: there's a stats row to read
    }

    private fun stopAlarm() {
        RingPlayer.stop(mediaPlayer)
        mediaPlayer = null

        try { videoPlayer?.stop() } catch (_: Exception) {}
        videoPlayer?.release()
        videoPlayer = null

        vibrator?.cancel()
    }
    
    override fun onDestroy() {
        super.onDestroy()
        if (currentRef?.get() === this) currentRef = null
        MainActivity.notifyRingChanged()
        screenOffReceiver?.let { try { unregisterReceiver(it) } catch (_: Exception) {} }
        screenOffReceiver = null
        pulseAnimators.forEach { it.cancel() }
        stopAlarm()
        // Kept alive by onSurfaceTextureDestroyed while detached; the view releases it itself if it still owns it.
        videoTexture?.let { st ->
            if (findViewById<android.view.TextureView>(R.id.videoView)?.surfaceTexture !== st) {
                try { st.release() } catch (_: Exception) {}
            }
        }
        videoTexture = null
        if (wakeLock?.isHeld == true) {
            wakeLock?.release()
        }
    }
}