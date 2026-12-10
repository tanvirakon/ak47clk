package app.firstring.alarm

import android.animation.ObjectAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Vibrator
import android.text.Editable
import android.text.TextWatcher
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * The ring screen (native, shown over the lock screen). Slide to turn off, snooze button (per-alarm length
 * and limit), wake-up tasks before OFF, then the good-morning screen (with today's plan when asked).
 * Also runs in "preview" mode from the alarm editor: just the wake-up tasks, no sound, nothing logged.
 */
class AlarmActivity : AppCompatActivity() {
    private var tone: RingPlayer.Tone? = null // only when AlarmService isn't running
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())

    private lateinit var spec: RingSpec
    private var preview = false
    private var recheck = false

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
        // Fullscreen ignores adjustResize: pan so the focused field stays above the keyboard.
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN)

        preview = intent.getBooleanExtra(EXTRA_PREVIEW, false)
        setContentView(R.layout.activity_alarm)
        volumeControlStream = android.media.AudioManager.STREAM_ALARM // volume keys adjust alarm volume

        val hour = intent.getIntExtra(AlarmScheduler.EXTRA_HOUR, 0)
        val minute = intent.getIntExtra(AlarmScheduler.EXTRA_MINUTE, 0)
        val alarmId = intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1)
        recheck = intent.getBooleanExtra(AlarmScheduler.EXTRA_RECHECK, false)
        spec = if (preview) previewSpec() else
            AlarmService.getInstance()?.takeIf { it.ringingId == alarmId }?.spec ?: RingSpec.of(this, alarmId)

        val calendar = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
        }
        val is24 = android.text.format.DateFormat.is24HourFormat(this)
        findViewById<TextView>(R.id.timeTextView).text =
            SimpleDateFormat(if (is24) "H:mm" else "h:mm", Locale.getDefault()).format(calendar.time)
        findViewById<TextView>(R.id.ampmTextView).apply {
            text = SimpleDateFormat("a", Locale.getDefault()).format(calendar.time).uppercase()
            visibility = if (is24) View.GONE else View.VISIBLE
        }
        findViewById<TextView>(R.id.dateTextView).text =
            SimpleDateFormat("EEEE, d MMMM", Locale.getDefault()).format(Calendar.getInstance().time)

        if (preview) {
            setupPreview()
            return
        }

        @Suppress("DEPRECATION")
        wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(
            PowerManager.FULL_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "FirstRing:AlarmWakeLock"
        ).apply { acquire(31 * 60 * 1000L) }

        // Label chip: the alarm's label, or a nudge when a failed wake-up check rings again.
        val label = if (recheck) "Wake-up check · time to get up" else AlarmScheduler.ringLabel(this, alarmId)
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
        setupSlide()
        setupSnooze()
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
        if (!preview && intent.getIntExtra(AlarmScheduler.EXTRA_ID, -1) == ringAlarmId &&
            !intent.getBooleanExtra(EXTRA_PREVIEW, false)
        ) return
        setIntent(intent)
        recreate()
    }

    companion object {
        /** Set true once the alarm video is actually playing (AlarmService checks this for its tone fallback). */
        @Volatile var videoStarted = false

        /** Editor's "Try it": show only the wake-up tasks, silently. */
        const val EXTRA_PREVIEW = "PREVIEW"
        const val EXTRA_BARRIERS = "BARRIERS"

        private const val UNDUCK_AFTER_MS = 20_000L
        private const val TAG = "AlarmActivity"

        private var currentRef: java.lang.ref.WeakReference<AlarmActivity>? = null

        /** The ring screen that's still ringing right now (main thread), or null. Not during the greeting after OFF. */
        fun current(): AlarmActivity? = currentRef?.get()?.takeIf { !it.isFinishing && !it.buttonDone && !it.closing }

        /** Opens the editor's preview of [barriersJson] (JSON array of {type, count, phrase}). */
        fun previewIntent(c: Context, barriersJson: String) = Intent(c, AlarmActivity::class.java).apply {
            putExtra(EXTRA_PREVIEW, true)
            putExtra(EXTRA_BARRIERS, barriersJson)
            val now = Calendar.getInstance()
            putExtra(AlarmScheduler.EXTRA_HOUR, now.get(Calendar.HOUR_OF_DAY))
            putExtra(AlarmScheduler.EXTRA_MINUTE, now.get(Calendar.MINUTE))
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS)
        }
    }

    val alarmId get() = ringAlarmId
    val ringTime get() = ringHour to ringMinute

    /**
     * Turned off from outside the screen (app banner, notification button, group switched off in the app).
     * Same as OFF here (logged, wake-up check), but no greeting: the user is somewhere else.
     * Never called for alarms with wake-up tasks (Ringing opens this screen instead).
     */
    fun turnOffFromOutside() {
        if (buttonDone) return
        buttonDone = true
        dismissAlarm(greet = false)
    }

    /** Auto-silence: nobody answered. The service already logged it; just close. */
    fun closeAfterAutoSilence() {
        if (buttonDone) return
        buttonDone = true
        stopAlarm()
        finish()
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

    private var ringHour = 0
    private var ringMinute = 0
    private var ringAlarmId = -1
    private var buttonDone = false // turned off / snoozed: ignore further input
    private var silenced = false
    private var screenOffReceiver: android.content.BroadcastReceiver? = null

    private fun dp(v: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics)

    // ---------------- snooze ----------------

    /** This ring may snooze at all (user alarm with a snooze length). */
    private val canSnooze get() = !preview && spec.userAlarm && spec.snoozeMin > 0

    /** Snoozes left in this run: null = unlimited. */
    private fun snoozesLeft(): Int? = RingMath.snoozesLeft(spec.maxSnoozes, RingLog.runInfo(this, ringAlarmId)?.snoozes ?: 0)

    private fun setupSnooze() {
        val btn = findViewById<View>(R.id.snoozeButton)
        val title = findViewById<TextView>(R.id.snoozeTitle)
        val sub = findViewById<TextView>(R.id.snoozeSub)
        val hint = findViewById<TextView>(R.id.ringHint)
        hint.text = if (spec.hasBarriers) "Slide, then finish your wake-up task" else "Slide to turn off"
        if (!canSnooze) {
            btn.visibility = View.GONE
            return
        }
        val left = snoozesLeft()
        if (left == 0) {
            title.text = "No snoozes left"
            btn.alpha = 0.5f
            btn.isEnabled = false
            btn.isClickable = false
            sub.visibility = View.GONE
            return
        }
        title.text = "Snooze ${spec.snoozeMin} min"
        if (left != null) {
            sub.text = if (left == 1) "Last snooze" else "$left left"
            sub.visibility = View.VISIBLE
        }
        btn.contentDescription = "Snooze for ${spec.snoozeMin} minutes"
        btn.setOnClickListener {
            if (buttonDone) return@setOnClickListener
            it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            buttonDone = true
            snoozeAlarm(spec.snoozeMin)
        }
    }

    private fun snoozeAlarm(minutes: Int) {
        try {
            AlarmScheduler.snooze(this, ringAlarmId, minutes)
            Toast.makeText(this, "Snoozed for $minutes min", Toast.LENGTH_SHORT).show()
        } catch (e: Exception) {
            Log.e(TAG, "Snooze failed", e)
        }
        RingLog.log(this, "snooze", ringAlarmId) { it.put("min", minutes) }
        dismissAlarm(log = false)
    }

    // ---------------- slide to stop ----------------

    private var nudge: ObjectAnimator? = null

    @SuppressLint("ClickableViewAccessibility")
    private fun setupSlide() {
        val track = findViewById<View>(R.id.slideTrack)
        val thumb = findViewById<View>(R.id.slideThumb)
        val label = findViewById<View>(R.id.slideLabel)
        val inset = dp(12f)
        var startX = 0f
        var done = false

        // A small nudge to the right now and then shows which way to slide.
        nudge = ObjectAnimator.ofFloat(thumb, View.TRANSLATION_X, 0f, dp(14f), 0f).apply {
            duration = 700
            startDelay = 1200
            repeatCount = ObjectAnimator.INFINITE
            repeatMode = ObjectAnimator.RESTART
            start()
        }

        fun max() = (track.width - thumb.width - inset).coerceAtLeast(1f)

        thumb.setOnTouchListener { v, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    nudge?.cancel(); nudge = null
                    v.animate().cancel()
                    startX = e.rawX - v.translationX
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (e.rawX - startX).coerceIn(0f, max())
                    v.translationX = dx
                    label.alpha = 1f - dx / max()
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (!done && v.translationX >= max() * 0.85f) {
                        done = true
                        v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        v.animate().translationX(max()).setDuration(90).withEndAction {
                            requestOff()
                            done = false
                            // Back to the start (still visible if a wake-up task opened on top).
                            v.animate().translationX(0f).setDuration(250).start()
                            label.animate().alpha(1f).setDuration(250).start()
                        }.start()
                    } else {
                        v.animate().translationX(0f).setDuration(260)
                            .setInterpolator(android.view.animation.OvershootInterpolator(1.4f)).start()
                        label.animate().alpha(1f).setDuration(200).start()
                    }
                    true
                }
                else -> false
            }
        }

        // TalkBack: double-tap actions instead of a drag.
        ViewCompat.addAccessibilityAction(track, "Turn off") { _, _ -> requestOff(); true }
        track.setOnClickListener { if (isTouchExplorationOn()) requestOff() }
    }

    private fun isTouchExplorationOn() = try {
        (getSystemService(Context.ACCESSIBILITY_SERVICE) as android.view.accessibility.AccessibilityManager).isTouchExplorationEnabled
    } catch (_: Exception) { false }

    /** Slide finished (or a button / accessibility action): wake-up tasks first if this alarm has any. */
    private fun requestOff() {
        if (buttonDone) return
        if (spec.hasBarriers && !barriersDone) showBarriers() else dismissAlarm()
    }

    // ---------------- wake-up tasks ----------------

    private var barrierIndex = 0
    private var barriersDone = false
    private var mathTotal = 0
    private var mathSolved = 0
    private var sum: MathBarrier.Sum? = null
    private val typedDigits = StringBuilder()
    private var phrase = ""
    private var keypadBuilt = false
    private val unduck = Runnable { duck(false) }

    private fun previewSpec(): RingSpec {
        val raw = intent.getStringExtra(EXTRA_BARRIERS) ?: "[]"
        val barriers = try {
            AlarmStore.Opts.fromJson(JSONObject().put("barriers", JSONArray(raw))).barriers
        } catch (_: Exception) { emptyList() }
        return RingSpec(
            userAlarm = false, tone = null, fadeInSec = 0, volume = null, vibrate = false, snoozeMin = 0,
            maxSnoozes = 0, barriers = barriers, wakeCheckMin = 0, askIntention = false,
        )
    }

    private fun setupPreview() {
        findViewById<View>(R.id.ringPanel).visibility = View.GONE
        if (!spec.hasBarriers) { finish(); return }
        showBarriers()
    }

    private fun showBarriers() {
        val panel = findViewById<View>(R.id.barrierPanel)
        findViewById<TextView>(R.id.barrierBack).apply {
            text = if (preview) "Close" else "Back"
            setOnClickListener { if (preview) finish() else hideBarriers() }
        }
        if (panel.visibility != View.VISIBLE) {
            panel.alpha = 0f
            panel.visibility = View.VISIBLE
            panel.animate().alpha(1f).setDuration(180).start()
        }
        touch()
        startTask(barrierIndex, fresh = sum == null && phrase.isEmpty())
    }

    private fun hideBarriers() {
        hideKeyboard()
        findViewById<View>(R.id.barrierPanel).visibility = View.GONE
        handler.removeCallbacks(unduck)
        duck(false)
    }

    private fun progressText(part: String?): String {
        val n = spec.barriers.size
        val task = if (n > 1) "TASK ${barrierIndex + 1} OF $n" else null
        return listOfNotNull(task, part).joinToString("  ·  ")
    }

    private fun startTask(i: Int, fresh: Boolean = true) {
        val b = spec.barriers[i]
        val math = findViewById<View>(R.id.mathBox)
        val type = findViewById<View>(R.id.typeBox)
        if (b.type == Barrier.MATH) {
            math.visibility = View.VISIBLE
            type.visibility = View.GONE
            findViewById<TextView>(R.id.barrierTitle).text = "Solve to turn off"
            buildKeypad()
            if (fresh || sum == null) {
                mathTotal = b.count
                mathSolved = 0
                nextSum()
            } else updateMath()
        } else {
            math.visibility = View.GONE
            type.visibility = View.VISIBLE
            findViewById<TextView>(R.id.barrierTitle).text = "Type this to turn off"
            if (fresh || phrase.isEmpty()) phrase = b.phrase ?: PhraseBarrier.pick()
            findViewById<TextView>(R.id.typePhrase).text = "“$phrase”"
            findViewById<TextView>(R.id.barrierProgress).text = progressText(null)
            setupTyping()
        }
    }

    private fun nextSum() {
        sum = MathBarrier.next()
        typedDigits.setLength(0)
        updateMath()
    }

    private fun updateMath() {
        findViewById<TextView>(R.id.mathSum).text = sum?.text
        findViewById<TextView>(R.id.mathAnswer).apply {
            text = if (typedDigits.isEmpty()) "" else "= $typedDigits"
            setTextColor(0xFFA9C1FF.toInt())
        }
        findViewById<TextView>(R.id.barrierProgress).text = progressText("SUM ${mathSolved + 1} OF $mathTotal")
    }

    private fun buildKeypad() {
        if (keypadBuilt) return
        keypadBuilt = true
        val grid = findViewById<GridLayout>(R.id.keypad)
        val keys = listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "✓")
        val h = dp(62f).toInt()
        val m = dp(5f).toInt()
        keys.forEach { k ->
            val cell = FrameLayout(this).apply {
                background = getDrawable(if (k == "✓") R.drawable.ring_key_accent else R.drawable.ring_key)
                isClickable = true
                isFocusable = true
                layoutParams = GridLayout.LayoutParams(
                    GridLayout.spec(GridLayout.UNDEFINED), GridLayout.spec(GridLayout.UNDEFINED, 1f)
                ).apply { width = 0; height = h; setMargins(m, m, m, m) }
            }
            when (k) {
                "⌫" -> cell.addView(ImageView(this).apply {
                    setImageResource(R.drawable.ic_ring_backspace)
                    layoutParams = FrameLayout.LayoutParams(dp(26f).toInt(), dp(26f).toInt(), Gravity.CENTER)
                })
                "✓" -> cell.addView(ImageView(this).apply {
                    setImageResource(R.drawable.ic_ring_check)
                    layoutParams = FrameLayout.LayoutParams(dp(28f).toInt(), dp(28f).toInt(), Gravity.CENTER)
                })
                else -> cell.addView(TextView(this).apply {
                    text = k
                    setTextColor(0xFFFFFFFF.toInt())
                    textSize = 26f
                    typeface = android.graphics.Typeface.create("sans-serif-light", android.graphics.Typeface.NORMAL)
                    gravity = Gravity.CENTER
                    layoutParams = FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT
                    )
                })
            }
            cell.contentDescription = when (k) { "⌫" -> "Delete"; "✓" -> "Check answer"; else -> k }
            cell.setOnClickListener { v ->
                v.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                onKey(k)
            }
            grid.addView(cell)
        }
    }

    private fun onKey(k: String) {
        touch()
        when (k) {
            "⌫" -> if (typedDigits.isNotEmpty()) typedDigits.setLength(typedDigits.length - 1)
            "✓" -> { checkSum(); return }
            else -> if (typedDigits.length < 6) typedDigits.append(k)
        }
        updateMath()
    }

    private fun checkSum() {
        val s = sum ?: return
        if (typedDigits.isEmpty()) return
        if (MathBarrier.isRight(s, typedDigits.toString())) {
            mathSolved++
            if (mathSolved >= mathTotal) { taskDone(); return }
            nextSum()
        } else {
            // Wrong: shake, show it in amber, then a fresh sum (no grinding the same one).
            findViewById<TextView>(R.id.mathAnswer).setTextColor(0xFFFFCC80.toInt())
            shake(findViewById(R.id.mathCard))
            handler.postDelayed({ if (!isFinishing) nextSum() }, 450)
        }
    }

    private var typingSetUp = false

    private fun setupTyping() {
        val input = findViewById<EditText>(R.id.typeInput)
        val error = findViewById<TextView>(R.id.typeError)
        input.setText("")
        error.visibility = View.INVISIBLE
        if (!typingSetUp) {
            typingSetUp = true
            input.addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    touch()
                    error.visibility = View.INVISIBLE
                    if (PhraseBarrier.matches(phrase, s?.toString() ?: "")) taskDone()
                }
            })
            input.setOnEditorActionListener { _, action, _ ->
                if (action == EditorInfo.IME_ACTION_DONE) {
                    if (PhraseBarrier.matches(phrase, input.text.toString())) taskDone()
                    else { error.visibility = View.VISIBLE; shake(input) }
                    true
                } else false
            }
        }
        input.requestFocus()
        input.postDelayed({
            (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .showSoftInput(input, InputMethodManager.SHOW_IMPLICIT)
        }, 200)
    }

    private fun taskDone() {
        hideKeyboard()
        window.decorView.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        sum = null
        phrase = ""
        barrierIndex++
        if (barrierIndex >= spec.barriers.size) {
            barriersDone = true
            if (preview) {
                Toast.makeText(this, "Done! That's what you'll do in the morning", Toast.LENGTH_LONG).show()
                finish()
            } else {
                findViewById<View>(R.id.barrierPanel).visibility = View.GONE
                dismissAlarm()
            }
        } else {
            startTask(barrierIndex)
        }
    }

    private fun hideKeyboard() {
        try {
            (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .hideSoftInputFromWindow(window.decorView.windowToken, 0)
        } catch (_: Exception) {}
    }

    private fun shake(v: View) {
        ObjectAnimator.ofFloat(v, View.TRANSLATION_X, 0f, dp(16f), -dp(16f), dp(10f), -dp(10f), dp(4f), 0f)
            .setDuration(380).start()
        v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
    }

    /** Someone is solving: keep the tone quiet; it comes back after [UNDUCK_AFTER_MS] without input. */
    private fun touch() {
        if (preview) return
        duck(true)
        handler.removeCallbacks(unduck)
        handler.postDelayed(unduck, UNDUCK_AFTER_MS)
    }

    private fun duck(on: Boolean) {
        if (preview) return
        AlarmService.getInstance()?.takeIf { it.ringingId == ringAlarmId }?.duck(on)
        tone?.duck(on)
        try { if (!silenced) videoPlayer?.setVolume(if (on) 0.15f else 1f, if (on) 0.15f else 1f) } catch (_: Exception) {}
    }

    // ---------------- hardware buttons (Settings > Buttons while ringing; switched off for now) ----------------

    /** Run the action chosen for a button. Returns false for "nothing" (normal behaviour). */
    private fun runButtonAction(key: String): Boolean {
        val action = ButtonPrefs.get(this, key)
        if (action == ButtonPrefs.NOTHING) return false
        if (buttonDone) return true
        val snooze = ButtonPrefs.snoozeMinutes(action)
        when {
            action == "silence" -> silenceAlarm()
            snooze != null && canSnooze && snoozesLeft() != 0 -> { buttonDone = true; snoozeAlarm(snooze) }
            else -> requestOff() // "off" (wake-up tasks first), or snooze when it isn't allowed
        }
        return true
    }

    /** Stop sound + vibration; the screen stays so you can still turn off / snooze. */
    private fun silenceAlarm() {
        if (silenced) return
        silenced = true
        AlarmService.getInstance()?.silence()
        tone?.stop()
        tone = null
        try { videoPlayer?.setVolume(0f, 0f) } catch (_: Exception) {}
        vibrator?.cancel()
        findViewById<TextView>(R.id.ringHint)?.text = "Silenced · slide to turn off"
    }

    override fun onKeyDown(keyCode: Int, event: android.view.KeyEvent): Boolean {
        val key = when (keyCode) {
            android.view.KeyEvent.KEYCODE_VOLUME_UP -> ButtonPrefs.VOL_UP
            android.view.KeyEvent.KEYCODE_VOLUME_DOWN -> ButtonPrefs.VOL_DOWN
            else -> return super.onKeyDown(keyCode, event)
        }
        if (preview || ButtonPrefs.get(this, key) == ButtonPrefs.NOTHING) return super.onKeyDown(keyCode, event)
        if (event.repeatCount == 0) runButtonAction(key)
        return true // consumed: no volume change
    }

    override fun onKeyUp(keyCode: Int, event: android.view.KeyEvent): Boolean {
        val key = when (keyCode) {
            android.view.KeyEvent.KEYCODE_VOLUME_UP -> ButtonPrefs.VOL_UP
            android.view.KeyEvent.KEYCODE_VOLUME_DOWN -> ButtonPrefs.VOL_DOWN
            else -> return super.onKeyUp(keyCode, event)
        }
        return if (preview || ButtonPrefs.get(this, key) == ButtonPrefs.NOTHING) super.onKeyUp(keyCode, event) else true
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
            Log.e(TAG, "Power button receiver failed", e)
        }
    }

    // ---------------- video / image / pulse ----------------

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
                        Log.e(TAG, "Keep video texture failed, re-attaching", e)
                        try {
                            videoTexture = st
                            p.setSurface(android.view.Surface(st))
                            p.seekTo(p.currentPosition) // forces a fresh frame onto the new surface
                        } catch (e2: Exception) { Log.e(TAG, "Re-attach video failed", e2) }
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
                        isLooping = true // loops until turned off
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
                            Log.e(TAG, "Video error $what/$extra, falling back to tone")
                            videoFailed()
                            true
                        }
                        prepareAsync()
                    }
                } catch (e: Exception) {
                    Log.e(TAG, "Video start failed", e)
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
        Log.w(TAG, "Video picture never rendered, showing the normal ring look")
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
            Log.e(TAG, "Ring image failed", e)
            null
        } ?: return false
        findViewById<ImageView>(R.id.imageView).apply {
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
                    ObjectAnimator.ofFloat(ring, View.SCALE_X, 0.85f, 1.5f).apply { repeatCount = android.animation.ValueAnimator.INFINITE },
                    ObjectAnimator.ofFloat(ring, View.SCALE_Y, 0.85f, 1.5f).apply { repeatCount = android.animation.ValueAnimator.INFINITE },
                    ObjectAnimator.ofFloat(ring, View.ALPHA, 0.7f, 0f).apply { repeatCount = android.animation.ValueAnimator.INFINITE }
                )
                duration = 2400
                startDelay = delay
                interpolator = android.view.animation.DecelerateInterpolator()
            }
            anim.start()
            pulseAnimators.add(anim)
        }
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
            val b = androidx.core.app.NotificationCompat.Builder(this, "alarm_ongoing")
                .setSmallIcon(R.drawable.ic_stat_brand)
                .setContentTitle("Alarm ringing")
                .setContentText(if (spec.hasBarriers) "Tap to open · finish your wake-up task to turn it off" else "Tap to open")
                // Way back to this screen after leaving it (it's hidden from Recents), or turn it off from here.
                .setContentIntent(Ringing.openScreenIntent(this, ringAlarmId, ringHour, ringMinute, recheck))
                .setOngoing(true)
                .setSilent(true)
            if (!spec.hasBarriers) b.addAction(Ringing.offAction(this))
            if (AlarmService.getInstance() != null) nm.notify(AlarmService.NOTIF_ID, b.build())
        } catch (e: Exception) {
            Log.e(TAG, "quietServiceNotification failed", e)
        }
    }

    private fun startAlarmSound() {
        tone = RingPlayer.startTone(this, spec.tone, spec.fadeInSec)
    }

    private fun startVibration() {
        vibrator = RingPlayer.startVibration(this, spec.vibrate)
    }

    /**
     * Off (or the end of a snooze). Repeating / later alarms are already scheduled by AlarmStore.onFired,
     * so nothing is cancelled in AlarmManager here: just stop the ringing and close.
     */
    private fun dismissAlarm(log: Boolean = true, greet: Boolean = log) {
        Log.d(TAG, "Dismissing alarm $ringAlarmId ($ringHour:$ringMinute)")
        buttonDone = true // the greeting may stay a moment: input must not turn it off twice
        nudge?.cancel()
        hideKeyboard()
        if (log) RingLog.log(this, "off", ringAlarmId)

        // Stop the service's tone/vibration right now (only if it's still ringing THIS alarm), then local sound/video.
        AlarmService.requestStop(ringAlarmId)
        stopAlarm()
        if (log) Ringing.afterOff(this, ringAlarmId)

        if (greet) showGreetingThenFinish() else finish()
    }

    private var closing = false

    /**
     * A moment of reward right after getting up: "Good morning" + an always-positive line, then close.
     * Alarms with "Ask for today's plan" stay until the plan is saved or put off (no timer while typing).
     * Sound is already off. Timer / test alarms just close.
     */
    private fun showGreetingThenFinish() {
        val info = RingLog.runInfo(this, ringAlarmId)
        val overlay = findViewById<View>(R.id.greetingOverlay)
        if (info == null || overlay == null) { finish(); return }
        findViewById<View>(R.id.ringPanel).visibility = View.GONE

        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        findViewById<TextView>(R.id.greetingTitle).text = when (hour) {
            in 4..11 -> "Good morning"
            in 12..16 -> "Good afternoon"
            else -> "Good evening"
        }
        findViewById<TextView>(R.id.greetingSub).text = when {
            !info.single -> "Turn the series off in the app\nto make it a clean morning"
            info.snoozes > 0 -> "You're up. Have a good day"
            else -> "Up on the first ring"
        }

        // Bottom stats row: alarm time · up at · streak (only when this morning keeps it going; always positive).
        val timeFmt = android.text.format.DateFormat.getTimeFormat(this)
        findViewById<TextView>(R.id.greetAlarm).text = timeFmt.format(java.util.Date(info.runStart))
        findViewById<TextView>(R.id.greetUp).text = timeFmt.format(java.util.Date())
        val streak = if (info.single && info.snoozes == 0) RingLog.streakIfCleanToday(this)?.takeIf { it > 0 } else null
        if (streak != null) {
            findViewById<TextView>(R.id.greetStreak).text = if (streak == 1) "1 day" else "$streak days"
        } else {
            findViewById<View>(R.id.greetStreakCol).visibility = View.GONE
        }

        fun close() {
            if (closing) return
            closing = true
            hideKeyboard()
            finish()
        }

        val ask = spec.askIntention && !Intentions.hasPlanToday(this)
        overlay.visibility = View.VISIBLE
        overlay.animate().alpha(1f).setDuration(220).start()
        if (ask) {
            setupIntentBox { close() }
        } else {
            overlay.setOnClickListener { close() }
            overlay.postDelayed({ close() }, 2600)
        }
    }

    /** "What will you get done today?": one main thing + up to 2 small ones. Save or Later. */
    private fun setupIntentBox(close: () -> Unit) {
        findViewById<View>(R.id.intentBox).visibility = View.VISIBLE
        val main = findViewById<EditText>(R.id.intentMain)
        val extras = findViewById<LinearLayout>(R.id.intentExtras)
        val add = findViewById<TextView>(R.id.intentAdd)
        add.setOnClickListener {
            if (extras.childCount >= 2) return@setOnClickListener
            val e = EditText(this).apply {
                background = getDrawable(R.drawable.ring_input)
                hint = "A small one"
                setHintTextColor(0x66FFFFFF)
                setTextColor(0xFFFFFFFF.toInt())
                textSize = 16f
                inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
                filters = arrayOf(android.text.InputFilter.LengthFilter(80))
                minHeight = dp(52f).toInt()
                setPadding(dp(18f).toInt(), 0, dp(18f).toInt(), 0)
                layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
                    .apply { topMargin = dp(10f).toInt() }
            }
            extras.addView(e)
            e.requestFocus()
            if (extras.childCount >= 2) add.visibility = View.GONE
        }
        findViewById<View>(R.id.intentSave).setOnClickListener {
            val text = main.text.toString().trim()
            if (text.isEmpty()) {
                shake(main)
                main.requestFocus()
                return@setOnClickListener
            }
            val more = (0 until extras.childCount).mapNotNull {
                (extras.getChildAt(it) as? EditText)?.text?.toString()?.trim()?.ifEmpty { null }
            }
            Intentions.savePlan(this, text, more)
            Toast.makeText(this, "Saved. Go get it", Toast.LENGTH_SHORT).show()
            close()
        }
        findViewById<View>(R.id.intentLater).setOnClickListener {
            Intentions.remindToPlan(this)
            close()
        }
        main.requestFocus()
        main.postDelayed({
            (getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager)
                .showSoftInput(main, InputMethodManager.SHOW_IMPLICIT)
        }, 300)
    }

    private fun stopAlarm() {
        tone?.stop()
        tone = null

        try { videoPlayer?.stop() } catch (_: Exception) {}
        videoPlayer?.release()
        videoPlayer = null

        vibrator?.cancel()
    }

    override fun onDestroy() {
        super.onDestroy()
        handler.removeCallbacksAndMessages(null)
        nudge?.cancel()
        // Left while solving a task: the service must not stay quiet.
        if (!preview && !buttonDone) duck(false)
        if (currentRef?.get() === this) currentRef = null
        if (!preview) MainActivity.notifyRingChanged()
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
