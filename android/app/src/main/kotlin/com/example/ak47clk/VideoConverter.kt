package com.example.ak47clk

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.Clock
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.transformer.DefaultAssetLoaderFactory
import androidx.media3.transformer.DefaultDecoderFactory
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import java.io.File

/**
 * One-time conversion of a picked non-H.264 video (AV1, VP9, HEVC...: some phones play the sound but
 * show a black ring screen) to H.264 + AAC MP4, at most 720p on the short side (faster, smaller, same look on
 * a phone screen). Uses Android's own decoders/encoders through Media3 Transformer. Main thread only.
 */
@OptIn(UnstableApi::class)
object VideoConverter {
    private const val TAG = "VideoConverter"
    private const val MAX_SHORT_SIDE = 720
    private val main = Handler(Looper.getMainLooper())
    private var running: Transformer? = null

    /**
     * Converts [input] into [output]. [onProgress] gets 0–100 now and then; [onDone] gets null on
     * success or the error. Starting a new conversion cancels a running one.
     */
    fun convert(c: Context, input: File, output: File, onProgress: (Int) -> Unit, onDone: (Exception?) -> Unit) {
        running?.cancel()
        output.delete()

        val app = c.applicationContext
        // Decode with Android's own software decoders first: vendor ones are what fail on these files
        // (e.g. MediaTek VP9). Fallback still tries the others if one won't start.
        val decoders = DefaultDecoderFactory.Builder(app)
            .setMediaCodecSelector(softwareFirst)
            .setEnableDecoderFallback(true)
            .build()

        val transformer = Transformer.Builder(app)
            .setAssetLoaderFactory(DefaultAssetLoaderFactory(app, decoders, Clock.DEFAULT))
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    finish(null)
                }

                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    Log.e(TAG, "Conversion failed", exportException)
                    output.delete()
                    finish(exportException)
                }

                private fun finish(e: Exception?) {
                    running = null
                    main.removeCallbacksAndMessages(null)
                    onDone(e)
                }
            })
            .build()

        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(input)))
            .setEffects(scaleDown(input)?.let { Effects(emptyList(), listOf(it)) } ?: Effects.EMPTY)
            .build()

        running = transformer
        try {
            transformer.start(item, output.path)
        } catch (e: Exception) {
            running = null
            onDone(e)
            return
        }

        // Transformer has no progress callback: poll it.
        val holder = ProgressHolder()
        main.post(object : Runnable {
            override fun run() {
                if (running !== transformer) return
                if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) onProgress(holder.progress)
                main.postDelayed(this, 500)
            }
        })
    }

    private val softwareFirst = MediaCodecSelector { mime, secure, tunneling ->
        MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling).sortedBy { !it.softwareOnly }
    }

    /** Height-based resize so the short side is at most 720 (aspect kept), or null if already small. */
    private fun scaleDown(f: File): Presentation? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(f.path)
            var w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            var h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            val rotation = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            if (rotation % 180 != 0) { val t = w; w = h; h = t } // size as shown on screen
            val short = minOf(w, h)
            if (short <= MAX_SHORT_SIDE) return null
            val outH = (h.toLong() * MAX_SHORT_SIDE / short).toInt() and 1.inv() // even, encoders need it
            Presentation.createForHeight(outH)
        } catch (e: Exception) {
            null
        } finally {
            try { r.release() } catch (_: Exception) {}
        }
    }
}
