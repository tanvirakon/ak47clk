package com.example.ak47clk.channel

import android.app.Activity
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.example.ak47clk.ButtonPrefs
import com.example.ak47clk.RingtoneStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Ringtone / video picker and hardware-button prefs. MainActivity forwards onActivityResult here. */
class SettingsChannel(private val activity: Activity) : ChannelHandler {
    private var pending: MethodChannel.Result? = null

    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "getRingtoneName" -> result.success(RingtoneStore.name(activity))

            "pickRingtone" -> launch(result, RINGTONE_REQUEST, "RINGTONE_ERROR", "No ringtone picker") {
                Intent(RingtoneManager.ACTION_RINGTONE_PICKER).apply {
                    putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                    putExtra(RingtoneManager.EXTRA_RINGTONE_TITLE, "Alarm ringtone")
                    putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                    putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                    putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, RingtoneStore.uriToPlay(activity))
                }
            }

            "pickVideo" -> launch(result, VIDEO_REQUEST, "VIDEO_ERROR", "No video picker") {
                val pick = Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "video/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
                Intent.createChooser(pick, "Choose alarm video")
            }

            "getButtons" -> result.success(ButtonPrefs.getJson(activity))
            "setButton" -> {
                ButtonPrefs.set(activity, call.argument<String>("key") ?: "", call.argument<String>("value") ?: "")
                result.success(true)
            }

            else -> return false
        }
        return true
    }

    @Suppress("DEPRECATION")
    private fun launch(result: MethodChannel.Result, request: Int, errCode: String, errMsg: String, intent: () -> Intent) {
        pending?.success(null) // an older picker never answered
        pending = result
        try {
            activity.startActivityForResult(intent(), request)
        } catch (e: Exception) {
            pending = null
            result.error(errCode, errMsg, e.message)
        }
    }

    /** Returns true if [requestCode] was one of ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != RINGTONE_REQUEST && requestCode != VIDEO_REQUEST) return false
        val res = pending ?: return true
        pending = null

        if (requestCode == VIDEO_REQUEST) {
            val src = data?.data
            if (resultCode != Activity.RESULT_OK || src == null) { res.success(null); return true }
            // Copy off the main thread (videos can be large), reply on main thread.
            val app = activity.applicationContext
            val main = Handler(Looper.getMainLooper())
            Thread {
                try {
                    RingtoneStore.saveVideo(app, src)
                    main.post { res.success(RingtoneStore.name(app)) }
                } catch (e: Exception) {
                    Log.e(TAG, "Saving video failed", e)
                    main.post { res.error("VIDEO_ERROR", "Could not save video", e.message) }
                }
            }.start()
            return true
        }

        if (resultCode == Activity.RESULT_OK) {
            @Suppress("DEPRECATION")
            val uri: Uri? = data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
            // "Default" entry returns the settings default uri -> store null = use system default
            val isDefault = uri == null || uri == Settings.System.DEFAULT_ALARM_ALERT_URI
            RingtoneStore.save(activity, if (isDefault) null else uri)
            res.success(RingtoneStore.name(activity))
        } else {
            res.success(null) // cancelled
        }
        return true
    }

    private companion object {
        const val TAG = "SettingsChannel"
        const val RINGTONE_REQUEST = 4747
        const val VIDEO_REQUEST = 4748
    }
}
