package app.firstring.alarm.channel

import android.app.Activity
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import app.firstring.alarm.MiuiPermissions
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Permission banners on the Alarm page: which are missing, and opening the right settings screen. */
class PermissionChannel(private val activity: Activity) : ChannelHandler {
    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "missingPermissions" -> result.success(missingPermissions())
            "openPermission" -> { openPermission(call.argument<String>("key") ?: ""); result.success(true) }
            "lockScreenPermissionOk" -> result.success(MiuiPermissions.allGranted(activity))
            "openLockScreenPermission" -> { MiuiPermissions.openEditor(activity); result.success(true) }
            else -> return false
        }
        return true
    }

    private val pkg get() = activity.packageName

    /** Keys of permissions still missing, in display order. Each check is version-guarded. */
    private fun missingPermissions(): List<String> {
        val out = mutableListOf<String>()
        if (!androidx.core.app.NotificationManagerCompat.from(activity).areNotificationsEnabled()) out.add("notifications")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            !(activity.getSystemService(Context.ALARM_SERVICE) as AlarmManager).canScheduleExactAlarms()) out.add("exactAlarm")
        if (Build.VERSION.SDK_INT >= 34 &&
            !activity.getSystemService(android.app.NotificationManager::class.java).canUseFullScreenIntent()) out.add("fullScreen")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(activity)) out.add("overlay")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !(activity.getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(pkg)) out.add("battery")
        if (!MiuiPermissions.allGranted(activity)) out.add("miuiLockScreen")
        return out
    }

    private fun openPermission(key: String) {
        when (key) {
            "notifications" -> {
                val prefs = activity.getSharedPreferences("settings_prefs", Context.MODE_PRIVATE)
                // Android 13+: first tap shows the system dialog; after that (or if denied) open settings.
                if (Build.VERSION.SDK_INT >= 33 && !prefs.getBoolean("notif_asked", false)) {
                    prefs.edit().putBoolean("notif_asked", true).apply()
                    activity.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 4749)
                } else {
                    openSettings(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, pkg)
                        else null
                    )
                }
            }
            "exactAlarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                openSettings(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$pkg")))
            "fullScreen" -> if (Build.VERSION.SDK_INT >= 34)
                openSettings(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$pkg")))
            "overlay" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                openSettings(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$pkg")))
            "battery" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                openSettings(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$pkg")))
            "miuiLockScreen" -> MiuiPermissions.openEditor(activity)
        }
    }

    /** Open a settings screen; fall back to the app's info page if this phone doesn't have it. */
    private fun openSettings(intent: Intent?) {
        try {
            if (intent != null) { activity.startActivity(intent); return }
        } catch (e: Exception) {
            Log.w(TAG, "Settings screen not available, opening app details", e)
        }
        try {
            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg")))
        } catch (e: Exception) {
            Log.e(TAG, "Could not open app settings", e)
        }
    }

    private companion object {
        const val TAG = "PermissionChannel"
    }
}
