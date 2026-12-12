package com.magpiethebrand.journal

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.google.common.collect.ImmutableList
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sqrt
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
            "videoSize" -> background(result) { videoSize(call.argument<String>("path")!!) }
            "audioLevel" -> background(result) { audioLevel(call.argument<String>("path")!!) }
            "makeMovie" -> makeMovie(call, result)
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

    /** The picture's size as shown: width and height swap for 90° and 270°. */
    private fun videoSize(path: String): Map<String, Int>? {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            val turn = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            return if (turn % 180 != 0) mapOf("width" to h, "height" to w) else mapOf("width" to w, "height" to h)
        } finally {
            r.release()
        }
    }

    /** RMS and peak of the sound in dBFS, or null when there's no sound. */
    private fun audioLevel(path: String): Map<String, Double>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val c = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = c
            c.configure(format, null, null, 0)
            c.start()
            val info = MediaCodec.BufferInfo()
            var sumSquares = 0.0
            var count = 0L
            var peak = 0.0
            var inputDone = false
            var isFloat = false
            while (true) {
                if (!inputDone) {
                    val i = c.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val buf = c.getInputBuffer(i)!!
                        val n = extractor.readSampleData(buf, 0)
                        if (n < 0) {
                            c.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            c.queueInputBuffer(i, 0, n, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val o = c.dequeueOutputBuffer(info, 10_000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val out = c.outputFormat
                    isFloat = out.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        out.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                } else if (o >= 0) {
                    val buf = c.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder())
                    buf.position(info.offset)
                    buf.limit(info.offset + info.size)
                    if (isFloat) {
                        val f = buf.asFloatBuffer()
                        while (f.hasRemaining()) {
                            val v = f.get().toDouble()
                            sumSquares += v * v
                            peak = maxOf(peak, abs(v))
                            count++
                        }
                    } else {
                        val s = buf.asShortBuffer()
                        while (s.hasRemaining()) {
                            val v = s.get() / 32768.0
                            sumSquares += v * v
                            peak = maxOf(peak, abs(v))
                            count++
                        }
                    }
                    c.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            if (count == 0L) return null
            fun db(v: Double) = if (v <= 1e-9) -120.0 else 20 * log10(v)
            return mapOf("rmsDb" to db(sqrt(sumSquares / count)), "peakDb" to db(peak))
        } finally {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            codec?.release()
            extractor.release()
        }
    }

    /**
     * Joins the clips in order, each fitted into the frame with its date
     * over it and its sound moved by its gain, then the outro frames as
     * still images. Clips without sound get silence (forced audio track).
     */
    private fun makeMovie(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("failed", "Busy", null)
            return
        }
        @Suppress("UNCHECKED_CAST")
        val clips = call.argument<List<Map<String, Any>>>("clips")!!
        val outroDir = File(call.argument<String>("outroFramesDir")!!)
        val fps = call.argument<Number>("outroFps")!!.toInt()
        val w = call.argument<Number>("width")!!.toInt()
        val h = call.argument<Number>("height")!!.toInt()
        val keepSound = call.argument<Boolean>("keepSound")!!
        val dst = call.argument<String>("dst")!!
        // * Claimed now, so Cancel during set-up (and a second call) see it.
        pending = result
        pendingDst = dst
        worker.execute {
            val frames = outroDir.listFiles { f -> f.name.endsWith(".png") }
                ?.sortedBy { it.name } ?: emptyList()
            main.post {
                if (pending !== result) return@post // Cancelled meanwhile.
                try {
                    val labels = LabelCache(w, h)
                    val fit = Presentation.createForWidthAndHeight(w, h, Presentation.LAYOUT_SCALE_TO_FIT)
                    val items = mutableListOf<EditedMediaItem>()
                    clips.forEachIndexed { i, c ->
                        val item = MediaItem.fromUri(Uri.fromFile(File(c["path"] as String)))
                        val video = mutableListOf<androidx.media3.common.Effect>(fit)
                        val png = c["labelPng"] as String
                        val x = (c["labelX"] as Number).toInt()
                        val y = (c["labelY"] as Number).toInt()
                        val label = object : BitmapOverlay() {
                            override fun getBitmap(presentationTimeUs: Long): Bitmap =
                                labels.get(png, x, y)
                        }
                        video.add(OverlayEffect(ImmutableList.of<androidx.media3.effect.TextureOverlay>(label)))
                        val audio = if (keepSound) {
                            listOf(gain((c["gainDb"] as Number).toFloat()))
                        } else {
                            listOf()
                        }
                        items.add(
                            EditedMediaItem.Builder(item)
                                .setRemoveAudio(!keepSound)
                                .setEffects(Effects(audio, video))
                                .build(),
                        )
                    }
                    frames.forEachIndexed { i, f ->
                        // * Whole milliseconds that still add up to the outro's length.
                        val ms = ((i + 1) * 1000L / fps) - (i * 1000L / fps)
                        val item = MediaItem.Builder()
                            .setUri(Uri.fromFile(f))
                            .setMimeType(MimeTypes.IMAGE_PNG)
                            .setImageDurationMs(ms)
                            .build()
                        items.add(
                            EditedMediaItem.Builder(item)
                                .setFrameRate(fps)
                                .setRemoveAudio(!keepSound)
                                .setEffects(Effects(listOf(), listOf(fit)))
                                .build(),
                        )
                    }
                    val composition = Composition.Builder(EditedMediaItemSequence.Builder(items).build())
                        .experimentalSetForceAudioTrack(keepSound)
                        .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
                        .build()
                    start(composition, dst, result)
                    watchProgress()
                } catch (e: Exception) {
                    finish { it.error("failed", e.message, null) }
                }
            }
        }
    }

    /** Scales the sound by [gainDb] and makes it stereo. */
    private fun gain(gainDb: Float): ChannelMixingAudioProcessor {
        val g = 10f.pow(gainDb / 20f)
        return ChannelMixingAudioProcessor().apply {
            putChannelMixingMatrix(ChannelMixingMatrix.create(1, 2).scaleBy(g))
            putChannelMixingMatrix(ChannelMixingMatrix.create(2, 2).scaleBy(g))
        }
    }

    /** Sends the running export's progress every 250 ms. */
    private fun watchProgress() {
        val holder = ProgressHolder()
        val tick = object : Runnable {
            override fun run() {
                val t = transformer ?: return
                if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                    sink?.success(holder.progress / 100.0)
                }
                main.postDelayed(this, 250)
            }
        }
        main.postDelayed(tick, 250)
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
        pending = result
        pendingDst = dst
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
                if (pending !== result) return@post // Cancelled meanwhile.
                if (duration < 1000) {
                    finish { it.error("too_short", "Shorter than a second", null) }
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
                // * HDR sources (10-bit phone video, iPhone HLG) become SDR: few
                // * phones can encode HDR H.264.
                val composition = Composition.Builder(EditedMediaItemSequence.Builder(edited).build())
                    .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
                    .build()
                start(composition, dst, result)
            }
        }
    }

    /** Exports [composition] to [dst] as H.264/AAC; answers [result] when done. */
    private fun start(composition: Composition, dst: String, result: MethodChannel.Result) {
        File(dst).delete()
        val t = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    sink?.success(1.0)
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
        t.start(composition, dst)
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

    /**
     * Date labels for the movie, made only when Media3 draws them: each is a
     * small PNG put onto a clear frame-sized bitmap at its place. Only the
     * last two are kept, so a year of clips doesn't fill the memory.
     */
    private class LabelCache(private val width: Int, private val height: Int) {
        private val kept = LinkedHashMap<String, Bitmap>()

        @Synchronized
        fun get(png: String, x: Int, y: Int): Bitmap {
            kept[png]?.let { return it }
            val frame = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            BitmapFactory.decodeFile(png)?.let { small ->
                android.graphics.Canvas(frame).drawBitmap(small, x.toFloat(), y.toFloat(), null)
                small.recycle()
            }
            kept[png] = frame
            if (kept.size > 2) kept.remove(kept.keys.first())
            return frame
        }
    }
}
