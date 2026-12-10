package app.firstring.alarm

import android.content.Intent
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import app.firstring.alarm.channel.AlarmChannel
import app.firstring.alarm.channel.ChannelHandler
import app.firstring.alarm.channel.ClockChannel
import app.firstring.alarm.channel.PermissionChannel
import app.firstring.alarm.channel.PlannerChannel
import app.firstring.alarm.channel.SettingsChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts Flutter and wires the one MethodChannel to the feature handlers in [app.firstring.alarm.channel].
 * Dart side: lib/platform/native_api.dart.
 */
class MainActivity : FlutterActivity() {
    private var pendingTab = -1
    private val settings by lazy { SettingsChannel(this) }

    companion object {
        private const val CHANNEL = "app.firstring.alarm/alarm"
        private const val TAG = "FirstRing"
        const val EXTRA_OPEN_TAB = "openTab"

        /** AppColors.night.bg (lib/ui/app_colors.dart). */
        private const val DARK_BG = 0xFF0A0D18.toInt()

        @Volatile
        private var channel: MethodChannel? = null

        private fun send(method: String, arg: Any? = null) {
            Handler(Looper.getMainLooper()).post {
                try { channel?.invokeMethod(method, arg) } catch (_: Exception) {}
            }
        }

        /** Timer / stopwatch changed from the notification: tell Flutter (if running) to reload. */
        fun notifyClockChanged() = send("clockChanged")

        /** A ring / snooze / off was logged: tell Flutter (if running) to refresh stats. */
        fun notifyStatsChanged() = send("statsChanged")

        /** A ring started or stopped: tell Flutter (if running) to show / hide the "Alarm ringing" banner. */
        fun notifyRingChanged() = send("ringChanged")

        /** Picked video being converted: 0–100, or -1 when done. */
        fun notifyVideoProgress(percent: Int) = send("videoProgress", percent)

        /** Alarms changed outside the app (notification Skip, a nap deleting itself): reload the list. */
        fun notifyAlarmsChanged() = send("alarmsChanged")

        /** Today's plan changed (notification Done / Not today / Tomorrow, good-morning screen). */
        fun notifyIntentionChanged() = send("intentionChanged")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The app is light unless the user turned Dark mode on (Flutter pref, lib/theme_provider.dart).
        // Match the window behind Flutter so there's no light flash before the first dark frame.
        val dark = try {
            getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).getBoolean("flutter.isDarkMode", false)
        } catch (_: Exception) { false }
        if (dark) window.setBackgroundDrawable(ColorDrawable(DARK_BG))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val tab = intent.getIntExtra(EXTRA_OPEN_TAB, -1)
        if (tab >= 0) {
            try { channel?.invokeMethod("openTab", tab) } catch (_: Exception) {}
        }
    }

    override fun onResume() {
        super.onResume()
        // Back from the permission dialog / settings: show a running timer / stopwatch right away.
        try { ClockNotif.timer(this); ClockNotif.stopwatch(this) } catch (_: Exception) {}
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingTab = intent?.getIntExtra(EXTRA_OPEN_TAB, -1) ?: -1

        // No permission popups on launch: the Alarm page lists missing ones as tappable banners.
        TickSound.init(this)

        // Import alarms from the old storage format once, and schedule them under new ids.
        if (AlarmStore.migrateIfNeeded(this)) AlarmScheduler.rescheduleAll(this)

        val handlers: List<ChannelHandler> = listOf(
            AlarmChannel(this),
            ClockChannel(this),
            settings,
            PermissionChannel(this),
            PlannerChannel(this),
        )

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                if (call.method == "takeOpenTab") {
                    // Notification tapped -> which tab to open (-1 = none)
                    result.success(pendingTab); pendingTab = -1
                } else if (handlers.none { it.handle(call, result) }) {
                    result.notImplemented()
                }
            } catch (e: Exception) {
                Log.e(TAG, "Method ${call.method} failed", e)
                result.error("ALARM_ERROR", e.message ?: "Failed", null)
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        settings.onActivityResult(requestCode, resultCode, data)
    }
}
