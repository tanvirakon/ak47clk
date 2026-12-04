package com.example.ak47clk.channel

import android.app.Activity
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.provider.Settings
import android.util.Log
import com.example.ak47clk.ButtonPrefs
import com.example.ak47clk.Io
import com.example.ak47clk.MainActivity
import com.example.ak47clk.VideoConverter
import com.example.ak47clk.RingLog
import com.example.ak47clk.RingtoneStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Ringtone / video / ring-screen-image pickers, hardware-button prefs and reset. MainActivity forwards onActivityResult here. */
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

            "getImageName" -> result.success(RingtoneStore.imageName(activity))

            "pickImage" -> launch(result, IMAGE_REQUEST, "IMAGE_ERROR", "No image picker") {
                val pick = Intent(Intent.ACTION_GET_CONTENT).apply {
                    type = "image/*"
                    addCategory(Intent.CATEGORY_OPENABLE)
                }
                Intent.createChooser(pick, "Choose ring screen image")
            }

            "removeImage" -> {
                RingtoneStore.removeImage(activity)
                result.success(true)
            }

            // Ringtone, video, image and buttons back to defaults (dark mode / accent live in Dart).
            "resetSettings" -> {
                RingtoneStore.reset(activity)
                ButtonPrefs.reset(activity)
                result.success(true)
            }

            "setStreakCache" -> {
                RingLog.saveStreakCache(activity, call.argument<String>("json") ?: "{}")
                result.success(true)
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
        if (requestCode != RINGTONE_REQUEST && requestCode != VIDEO_REQUEST && requestCode != IMAGE_REQUEST) return false
        val res = pending ?: return true
        pending = null

        if (requestCode == VIDEO_REQUEST || requestCode == IMAGE_REQUEST) {
            val src = data?.data
            if (resultCode != Activity.RESULT_OK || src == null) { res.success(null); return true }
            val video = requestCode == VIDEO_REQUEST
            // Copy off the main thread (files can be large), reply on main thread.
            // runCatching also catches OutOfMemoryError on a huge image.
            val app = activity.applicationContext
            Io.run({
                if (video) RingtoneStore.saveVideo(app, src) else { RingtoneStore.saveImage(app, src); null }
            }) { r ->
                r.onSuccess { pendingVideo ->
                    if (pendingVideo != null) convertVideo(pendingVideo, res)
                    else res.success(if (video) RingtoneStore.name(app) else RingtoneStore.imageName(app))
                }.onFailure { e ->
                    Log.e(TAG, "Saving ${if (video) "video" else "image"} failed", e)
                    if (e is RingtoneStore.UnsupportedVideoException) res.error("VIDEO_UNSUPPORTED", e.message, null)
                    else if (video) res.error("VIDEO_ERROR", "Could not save video", e.message)
                    else res.error("IMAGE_ERROR", "Could not use that image", e.message)
                }
            }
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

    /** The phone can't show this video smoothly (e.g. AV1): convert it once, then store it. Progress -> Dart. */
    private fun convertVideo(p: RingtoneStore.PendingVideo, res: MethodChannel.Result) {
        val app = activity.applicationContext
        val out = RingtoneStore.convertedFile(app)
        MainActivity.notifyVideoProgress(0)
        VideoConverter.convert(app, p.file, out, onProgress = { MainActivity.notifyVideoProgress(it) }) { e ->
            p.file.delete()
            MainActivity.notifyVideoProgress(-1)
            if (e != null) {
                res.error("VIDEO_ERROR", "Couldn't convert that video. Pick another one.", e.message)
                return@convert
            }
            try {
                RingtoneStore.storeVideo(app, out, p.name)
                res.success(RingtoneStore.name(app))
            } catch (e2: Exception) {
                out.delete()
                res.error("VIDEO_ERROR", "Could not save video", e2.message)
            }
        }
    }

    private companion object {
        const val TAG = "SettingsChannel"
        const val RINGTONE_REQUEST = 4747
        const val VIDEO_REQUEST = 4748
        const val IMAGE_REQUEST = 4749
    }
}
