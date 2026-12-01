package com.example.ak47clk

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import android.media.RingtoneManager
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File

/**
 * Stores the user-chosen alarm sound: either a system tone or a video copied into app storage,
 * plus an optional ring screen image (used only with a tone).
 * Separate prefs file so alarm cleanup never wipes it.
 */
object RingtoneStore {
    private const val PREFS = "settings_prefs"
    private const val KEY_TONE = "ringtone_uri"
    private const val KEY_MODE = "ringtone_mode"        // "tone" | "video"
    private const val KEY_VIDEO_NAME = "video_name"
    private const val VIDEO_FILE = "alarm_video"
    private const val KEY_IMAGE_NAME = "image_name"
    private const val IMAGE_FILE = "alarm_image"
    private const val MAX_IMAGE_PX = 2048

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---- tone ----
    fun save(context: Context, uri: Uri?) {
        prefs(context).edit()
            .putString(KEY_TONE, uri?.toString())
            .putString(KEY_MODE, "tone")
            .apply()
        videoFile(context).delete() // free storage when switching back to a tone
    }

    fun savedUri(context: Context): Uri? =
        prefs(context).getString(KEY_TONE, null)?.let { Uri.parse(it) }

    /** Tone uri to play: saved tone, else system default alarm. (Also the fallback in video mode.) */
    fun uriToPlay(context: Context): Uri =
        savedUri(context) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)

    // ---- video ----
    fun videoFile(context: Context) = File(context.filesDir, VIDEO_FILE)

    /** True if video mode is selected and the copied file exists. */
    fun isVideoMode(context: Context): Boolean =
        prefs(context).getString(KEY_MODE, "tone") == "video" && videoFile(context).length() > 0

    /** Copies the picked video into app storage (blocking - call off the main thread). */
    fun saveVideo(context: Context, source: Uri) {
        val tmp = File(context.filesDir, "$VIDEO_FILE.tmp")
        try {
            context.contentResolver.openInputStream(source)!!.use { input ->
                tmp.outputStream().use { input.copyTo(it, 1 shl 16) }
            }
        } catch (e: Exception) {
            tmp.delete() // never leave a half-copied file behind; old video stays intact
            throw e
        }
        val dest = videoFile(context)
        dest.delete()
        if (!tmp.renameTo(dest)) throw IllegalStateException("Could not store video")
        prefs(context).edit()
            .putString(KEY_MODE, "video")
            .putString(KEY_VIDEO_NAME, displayName(context, source) ?: "Video")
            .apply()
    }

    // ---- ring screen image (shown behind the ring screen in tone mode; a video overrides it) ----
    fun imageFile(context: Context) = File(context.filesDir, IMAGE_FILE)

    fun hasImage(context: Context): Boolean = imageFile(context).length() > 0

    fun imageName(context: Context): String? =
        if (hasImage(context)) prefs(context).getString(KEY_IMAGE_NAME, null) ?: "Image" else null

    /**
     * Copies the picked image, fixes its rotation and shrinks it to at most [MAX_IMAGE_PX] on the long side
     * (camera photos are huge; decoding one on the ring screen could run out of memory).
     * Blocking - call off the main thread.
     */
    fun saveImage(context: Context, source: Uri) {
        val raw = File(context.filesDir, "$IMAGE_FILE.raw")
        val tmp = File(context.filesDir, "$IMAGE_FILE.tmp")
        try {
            context.contentResolver.openInputStream(source)!!.use { input ->
                raw.outputStream().use { input.copyTo(it, 1 shl 16) }
            }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(raw.path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalArgumentException("Not an image")
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_IMAGE_PX) sample *= 2
            var bmp = BitmapFactory.decodeFile(raw.path, BitmapFactory.Options().apply { inSampleSize = sample })
                ?: throw IllegalArgumentException("Could not read image")

            val long = maxOf(bmp.width, bmp.height)
            val m = Matrix()
            if (long > MAX_IMAGE_PX) (MAX_IMAGE_PX.toFloat() / long).let { m.postScale(it, it) }
            val degrees = try {
                when (ExifInterface(raw.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            } catch (_: Exception) { 0f }
            if (degrees != 0f) m.postRotate(degrees)
            if (!m.isIdentity) {
                val t = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
                if (t !== bmp) bmp.recycle()
                bmp = t
            }
            tmp.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 90, it) }
            bmp.recycle()

            val dest = imageFile(context)
            dest.delete()
            if (!tmp.renameTo(dest)) throw IllegalStateException("Could not store image")
            prefs(context).edit().putString(KEY_IMAGE_NAME, displayName(context, source) ?: "Image").apply()
        } finally {
            raw.delete()
            tmp.delete() // never leave half-written files; the old image stays intact on failure
        }
    }

    fun removeImage(context: Context) {
        imageFile(context).delete()
        prefs(context).edit().remove(KEY_IMAGE_NAME).apply()
    }

    /** Back to defaults: system alarm tone, no video, no image; their files are deleted to free space. */
    fun reset(context: Context) {
        prefs(context).edit().clear().apply()
        listOf(VIDEO_FILE, "$VIDEO_FILE.tmp", IMAGE_FILE, "$IMAGE_FILE.tmp", "$IMAGE_FILE.raw")
            .forEach { File(context.filesDir, it).delete() }
    }

    private fun displayName(context: Context, uri: Uri): String? = try {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (e: Exception) { null }

    // ---- label for settings ----
    fun name(context: Context): String {
        if (isVideoMode(context)) {
            return "Video: " + (prefs(context).getString(KEY_VIDEO_NAME, null) ?: "Video")
        }
        val uri = savedUri(context) ?: return "Default"
        return try {
            RingtoneManager.getRingtone(context, uri)?.getTitle(context) ?: "Default"
        } catch (e: Exception) {
            "Default"
        }
    }
}
