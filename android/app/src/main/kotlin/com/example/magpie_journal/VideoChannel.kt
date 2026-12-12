package com.magpiethebrand.journal

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

/**
 * The `chirp/video` channel: trims One second a day clips and makes the
 * movie with Media3 Transformer. Errors use the codes `too_short`,
 * `failed` and `cancelled` (see lib/services/video_native.dart).
 */
@OptIn(UnstableApi::class)
class VideoChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null

    /** The running export and the result waiting for it. */
    private var transformer: Transformer? = null
    private var pending: MethodChannel.Result? = null
    private var pendingDst: String? = null

    init {
        MethodChannel(messenger, "chirp/video").setMethodCallHandler(this)
        EventChannel(messenger, "chirp/video/progress").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "durationMs" -> background(result) { durationMs(call.argument<String>("path")!!) }
            "firstFrame" -> background(result) {
                firstFrame(call.argument<String>("path")!!, call.argument<String>("dst")!!)
            }
            "trim" -> trim(
                call.argument<String>("src")!!,
                call.argument<Number>("startMs")!!.toLong(),
                call.argument<Number>("lengthMs")!!.toLong(),
                call.argument<String>("dst")!!,
                result,
            )
            "cancel" -> {
                cancelRunning()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [work] off the main thread and answers on it. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.message, null) }
            }
        }
    }

    private fun durationMs(path: String): Long {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            return r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
        } finally {
            r.release()
        }
    }

    /** The shorter of the video's width and height (rotation doesn't matter). */
    private fun shortSide(path: String): Int {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            return min(w, h)
        } finally {
            r.release()
        }
    }

    private fun firstFrame(path: String, dst: String): String {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val frame = r.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: throw IllegalStateException("No frame")
            val scale = min(1f, 480f / max(frame.width, frame.height))
            val small = if (scale < 1f) {
                Bitmap.createScaledBitmap(
                    frame,
                    (frame.width * scale).toInt(),
                    (frame.height * scale).toInt(),
                    true,
                )
            } else {
                frame
            }
            FileOutputStream(dst).use { small.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            return dst
        } finally {
            r.release()
        }
    }

    private fun trim(
        src: String,
        startMs: Long,
        lengthMs: Long,
        dst: String,
        result: MethodChannel.Result,
    ) {
        if (pending != null) {
            result.error("failed", "Busy", null)
            return
        }
        worker.execute {
            val duration = try {
                durationMs(src)
            } catch (e: Exception) {
                0L
            }
            val shortSide = try {
                shortSide(src)
            } catch (e: Exception) {
                0
            }
            main.post {
                if (duration < 1000) {
                    result.error("too_short", "Shorter than a second", null)
                    return@post
                }
                val clipping = MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(startMs)
                    .setEndPositionMs(min(startMs + lengthMs, duration))
                    .build()
                val item = MediaItem.Builder()
                    .setUri(Uri.fromFile(File(src)))
                    .setClippingConfiguration(clipping)
                    .build()
                // * Keeps the source size; only bigger sources shrink to 1080p.
                val effects = if (shortSide > 1080) {
                    Effects(listOf(), listOf(Presentation.createForShortSide(1080)))
                } else {
                    Effects.EMPTY
                }
                val edited = EditedMediaItem.Builder(item).setEffects(effects).build()
                start(edited, dst, result)
            }
        }
    }

    /** Exports [edited] to [dst] as H.264/AAC; answers [result] when done. */
    private fun start(edited: EditedMediaItem, dst: String, result: MethodChannel.Result) {
        File(dst).delete()
        val t = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    finish { it.success(null) }
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    File(dst).delete()
                    finish { it.error("failed", exportException.message, null) }
                }
            })
            .build()
        transformer = t
        pending = result
        pendingDst = dst
        t.start(edited, dst)
    }

    private fun finish(answer: (MethodChannel.Result) -> Unit) {
        val result = pending ?: return
        pending = null
        pendingDst = null
        transformer = null
        answer(result)
    }

    private fun cancelRunning() {
        transformer?.cancel()
        pendingDst?.let { File(it).delete() }
        finish { it.error("cancelled", "Cancelled", null) }
    }
}
