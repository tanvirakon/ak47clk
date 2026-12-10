package app.firstring.alarm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import java.text.DateFormat
import java.util.Date

/**
 * Silent ongoing notifications for the timer and stopwatch.
 * Controls are round buttons INSIDE our own layout (not notification actions): Xiaomi HyperOS
 * and other skins hide normal action buttons, and stock Android only shows them when expanded.
 * This way they're visible and tappable in the compact view everywhere.
 * Running = can't be swiped (on Android 14+ a swipe just re-posts it). Paused = swipe resets.
 */
object ClockNotif {
    // v2: IMPORTANCE_DEFAULT (still silent). LOW put it in the collapsed "Silent" section on Android 14.
    // Channel importance can't change after creation, hence a new id.
    private const val CHANNEL = "clock_ongoing_v2"
    private const val OLD_CHANNEL = "clock_ongoing"
    const val TIMER_ID = NotifIds.TIMER
    const val STOPWATCH_ID = NotifIds.STOPWATCH

    /** Tab codes for the app (lib/home_shell.dart): Timer tab, and Timer tab on its Stopwatch side. */
    const val TAB_TIMER = 1
    const val TAB_STOPWATCH = 10

    /** Same order as AccentOption list in lib/theme_provider.dart (the darker "light theme" shades). */
    private val ACCENTS = intArrayOf(
        0xFF3B6FD8.toInt(), 0xFF1E8E5A.toInt(), 0xFF7B4FD6.toInt(),
        0xFFD9661F.toInt(), 0xFFC2407A.toInt(), 0xFF0E8A8A.toInt(),
    )

    private fun nm(c: Context) = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(c: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = nm(c)
        if (nm.getNotificationChannel(CHANNEL) != null) return
        try { nm.deleteNotificationChannel(OLD_CHANNEL) } catch (_: Exception) {}
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "Timer & stopwatch", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Controls for a running timer or stopwatch"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            }
        )
    }

    /** App accent from Flutter's prefs (key flutter.accentIndex), so the buttons match the app. */
    private fun accent(c: Context): Int = try {
        val i = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getLong("flutter.accentIndex", 0L).toInt()
        ACCENTS[i.coerceIn(0, ACCENTS.size - 1)]
    } catch (_: Exception) { ACCENTS[0] }

    private val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)

    private fun action(c: Context, act: String, req: Int): PendingIntent =
        PendingIntent.getBroadcast(c, req, Intent(c, ClockActionReceiver::class.java).setAction(act), piFlags)

    private fun openTab(c: Context, tab: Int): PendingIntent {
        val i = Intent(c, MainActivity::class.java)
            .putExtra(MainActivity.EXTRA_OPEN_TAB, tab)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(c, RequestCodes.OPEN_TAB + tab, i, piFlags)
    }

    private fun base(c: Context, title: String, text: String, tab: Int, ongoing: Boolean, swipeAction: String, req: Int) =
        NotificationCompat.Builder(c, CHANNEL)
            .setSmallIcon(if (tab == TAB_TIMER) R.drawable.ic_stat_timer else R.drawable.ic_stat_stopwatch)
            // Title/text are the fallback (lock screen "hide content", accessibility, very old skins).
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setOngoing(ongoing)
            .setAutoCancel(false)
            .setContentIntent(openTab(c, tab))
            .setDeleteIntent(action(c, swipeAction, req))

    /** One inline button: an icon (or short text like "+1") on an accent circle. */
    private class Btn(val icon: Int, val text: String?, val pi: PendingIntent)

    private val SLOTS = arrayOf(
        intArrayOf(R.id.b1, R.id.b1bg, R.id.b1icon, R.id.b1text),
        intArrayOf(R.id.b2, R.id.b2bg, R.id.b2icon, R.id.b2text),
        intArrayOf(R.id.b3, R.id.b3bg, R.id.b3icon, R.id.b3text),
    )

    /**
     * Live clock (Chronometer ticks by itself, no app updates) + line + buttons.
     * [chronoBase] is in elapsedRealtime; [staticText] replaces the live clock (paused / pre-Android 7 countdown).
     */
    private fun view(c: Context, sub: String, chronoBase: Long, countDown: Boolean, staticText: String?,
                     buttons: List<Btn>): RemoteViews {
        val v = RemoteViews(c.packageName, R.layout.notif_clock)
        if (staticText != null) {
            v.setViewVisibility(R.id.chrono, View.GONE)
            v.setViewVisibility(R.id.staticTime, View.VISIBLE)
            v.setTextViewText(R.id.staticTime, staticText)
        } else {
            v.setViewVisibility(R.id.chrono, View.VISIBLE)
            v.setViewVisibility(R.id.staticTime, View.GONE)
            if (countDown && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) v.setChronometerCountDown(R.id.chrono, true)
            v.setChronometer(R.id.chrono, chronoBase, null, true)
        }
        v.setTextViewText(R.id.sub, sub)

        val color = accent(c)
        SLOTS.forEachIndexed { i, (frame, bg, icon, text) ->
            val b = buttons.getOrNull(i)
            if (b == null) { v.setViewVisibility(frame, View.GONE); return@forEachIndexed }
            v.setViewVisibility(frame, View.VISIBLE)
            v.setInt(bg, "setColorFilter", color)
            if (b.text != null) {
                v.setViewVisibility(icon, View.GONE)
                v.setViewVisibility(text, View.VISIBLE)
                v.setTextViewText(text, b.text)
            } else {
                v.setViewVisibility(text, View.GONE)
                v.setViewVisibility(icon, View.VISIBLE)
                v.setImageViewResource(icon, b.icon)
            }
            v.setOnClickPendingIntent(frame, b.pi)
        }
        return v
    }

    /** Same compact row collapsed and expanded, so nothing changes or hides when you expand. */
    private fun setView(b: NotificationCompat.Builder, v: RemoteViews) {
        b.setCustomContentView(v).setCustomBigContentView(v).setCustomHeadsUpContentView(v)
    }

    private fun post(c: Context, id: Int, b: NotificationCompat.Builder) {
        try {
            ensureChannel(c)
            nm(c).notify(id, b.build())
        } catch (e: Exception) {
            Log.e("ClockNotif", "notify failed", e) // e.g. notifications blocked: timer still rings
        }
    }

    private fun cancel(c: Context, id: Int) {
        try { nm(c).cancel(id) } catch (_: Exception) {}
    }

    private fun fmt(ms: Long, roundUp: Boolean): String {
        val sec = if (roundUp) (ms + 999) / 1000 else ms / 1000
        val h = sec / 3600; val m = (sec / 60) % 60; val s = sec % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
    }

    // ---------------- timer ----------------

    fun timer(c: Context) {
        val s = TimerStore.state(c)
        val now = System.currentTimeMillis()
        if (!(s.running && s.end > now) && !s.paused) { cancel(c, TIMER_ID); return }

        val running = s.running
        val endText = DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(s.end))
        val buttons = listOf(
            if (running) Btn(R.drawable.ic_n_pause, null, action(c, ClockActionReceiver.TIMER_TOGGLE, 2))
            else Btn(R.drawable.ic_n_play, null, action(c, ClockActionReceiver.TIMER_TOGGLE, 2)),
            Btn(0, "+1", action(c, ClockActionReceiver.TIMER_ADD, 3)),
            Btn(R.drawable.ic_n_close, null, action(c, ClockActionReceiver.TIMER_CANCEL, 4)),
        )
        val v = when {
            running && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N ->
                view(c, "Ends $endText", SystemClock.elapsedRealtime() + (s.end - now), true, null, buttons)
            running -> view(c, "Timer", 0, false, "Ends $endText", buttons) // no countdown before Android 7
            else -> view(c, "Paused", 0, false, fmt(s.left, true), buttons)
        }
        val b = base(c, if (running) "Timer · ends $endText" else "Timer paused · ${fmt(s.left, true)}",
            if (running) "Ends $endText" else "${fmt(s.left, true)} left", TAB_TIMER, running,
            ClockActionReceiver.TIMER_SWIPED, 1)
        setView(b, v)
        post(c, TIMER_ID, b)
    }

    // ---------------- stopwatch ----------------

    fun stopwatch(c: Context) {
        val s = StopwatchStore.state(c)
        if (!s.active) { cancel(c, STOPWATCH_ID); return }

        val elapsed = s.elapsed()
        val sub = when {
            s.laps.isEmpty() -> if (s.running) "Stopwatch" else "Paused"
            else -> {
                val last = s.laps.last() - (if (s.laps.size > 1) s.laps[s.laps.size - 2] else 0)
                "${if (s.running) "" else "Paused · "}Lap ${s.laps.size}: ${fmt(last, false)}"
            }
        }
        val buttons = buildList {
            add(if (s.running) Btn(R.drawable.ic_n_pause, null, action(c, ClockActionReceiver.SW_TOGGLE, 12))
                else Btn(R.drawable.ic_n_play, null, action(c, ClockActionReceiver.SW_TOGGLE, 12)))
            if (s.running) add(Btn(R.drawable.ic_n_flag, null, action(c, ClockActionReceiver.SW_LAP, 13)))
            add(Btn(R.drawable.ic_n_reset, null, action(c, ClockActionReceiver.SW_RESET, 14)))
        }
        val v = if (s.running) view(c, sub, SystemClock.elapsedRealtime() - elapsed, false, null, buttons)
            else view(c, sub, 0, false, fmt(elapsed, false), buttons)
        val b = base(c, if (s.running) "Stopwatch" else "Stopwatch paused · ${fmt(elapsed, false)}", sub,
            TAB_STOPWATCH, s.running, ClockActionReceiver.SW_SWIPED, 11)
        setView(b, v)
        post(c, STOPWATCH_ID, b)
    }
}
