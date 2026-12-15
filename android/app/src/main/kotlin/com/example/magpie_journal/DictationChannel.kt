package com.magpiethebrand.journal

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.ModelDownloadListener
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/**
 * `chirp/dictation`: the phone's on-device speech recognizer only
 * (createOnDeviceSpeechRecognizer, Android 12+). Audio never leaves the
 * phone; there is no fallback to a recognizer that might send it.
 * Events go to `chirp/dictation/events` as {type: partial|final|end|error}.
 */
class DictationChannel(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { main.post(it) }
    private var sink: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null
    private var listening = false

    /** Phrases in a row that ended without hearing anything. */
    private var misses = 0
    private var locale = ""

    init {
        MethodChannel(messenger, "chirp/dictation").setMethodCallHandler { call, result ->
            val tag = call.argument<String>("locale") ?: ""
            when (call.method) {
                "check" -> check(tag) { result.success(it) }
                "locales" -> locales { result.success(it) }
                "start" -> { start(tag); result.success(null) }
                "stop" -> { stop(); result.success(null) }
                "canDownloadModel" -> canDownload(tag) { result.success(it) }
                "downloadModel" -> { download(tag); result.success(null) }
                "startPcm" -> result.success(startPcm())
                "stopPcm" -> { stopPcm(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "chirp/dictation/events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    sink = events
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                }
            },
        )
    }

    /** Raw mic audio for Whistle: 16 kHz mono float, ~100 ms frames. */
    private var pcmSink: EventChannel.EventSink? = null
    private var recorder: AudioRecord? = null
    private var pcmThread: Thread? = null

    init {
        EventChannel(messenger, "chirp/dictation/pcm").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pcmSink = events
                }

                override fun onCancel(arguments: Any?) {
                    pcmSink = null
                }
            },
        )
    }

    @SuppressLint("MissingPermission") // Dart asks for the mic first.
    private fun startPcm(): Boolean {
        stopPcm()
        val rate = 16000
        val min = AudioRecord.getMinBufferSize(
            rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT,
        )
        if (min <= 0) return false
        val r = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION, rate,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT,
                maxOf(min, rate * 4),
            )
        } catch (e: Exception) {
            return false
        }
        if (r.state != AudioRecord.STATE_INITIALIZED) {
            r.release()
            return false
        }
        recorder = r
        r.startRecording()
        pcmThread = Thread {
            val frame = FloatArray(rate / 10)
            while (recorder === r) {
                var got = 0
                while (got < frame.size && recorder === r) {
                    val n = r.read(frame, got, frame.size - got, AudioRecord.READ_BLOCKING)
                    if (n <= 0) break
                    got += n
                }
                if (got == 0 || recorder !== r) break
                val out = frame.copyOf(got)
                main.post { pcmSink?.success(out) }
            }
        }.apply { start() }
        return true
    }

    private fun stopPcm() {
        val r = recorder ?: return
        recorder = null
        try {
            r.stop()
        } catch (_: Exception) {
        }
        pcmThread?.join(500)
        pcmThread = null
        r.release()
    }

    private fun send(type: String, text: String = "") {
        main.post { sink?.success(mapOf("type" to type, "text" to text)) }
    }

    private fun onDevice(): Boolean =
        Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    private fun check(tag: String, done: (String) -> Unit) {
        if (Build.VERSION.SDK_INT < 31) return done("oldAndroid")
        if (!onDevice()) return done("notSupported")
        if (Build.VERSION.SDK_INT < 33) return done("ok")
        support(tag) { s ->
            when {
                s == null -> done("ok")
                s.installedOnDeviceLanguages.any { same(it, tag) } -> done("ok")
                else -> done("noOfflineModel")
            }
        }
    }

    private fun locales(done: (List<String>) -> Unit) {
        if (Build.VERSION.SDK_INT < 33 || !onDevice()) return done(emptyList())
        support("") { s -> done(s?.installedOnDeviceLanguages ?: emptyList()) }
    }

    private fun canDownload(tag: String, done: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < 33 || !onDevice()) return done(false)
        support(tag) { s ->
            done(
                s != null && (
                    s.supportedOnDeviceLanguages.any { same(it, tag) } ||
                        s.pendingOnDeviceLanguages.any { same(it, tag) }
                    ),
            )
        }
    }

    /** The recognizer's languages, or null when it can't say. */
    @RequiresApi(33)
    private fun support(tag: String, done: (RecognitionSupport?) -> Unit) {
        main.post {
            val r = try {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            } catch (e: Exception) {
                done(null)
                return@post
            }
            var answered = false
            fun answer(s: RecognitionSupport?) {
                if (answered) return
                answered = true
                r.destroy()
                done(s)
            }
            try {
                r.checkRecognitionSupport(
                    intent(tag),
                    mainExecutor,
                    object : RecognitionSupportCallback {
                        override fun onSupportResult(recognitionSupport: RecognitionSupport) =
                            answer(recognitionSupport)

                        override fun onError(error: Int) = answer(null)
                    },
                )
            } catch (e: Exception) {
                answer(null)
            }
        }
    }

    private fun download(tag: String) {
        if (Build.VERSION.SDK_INT < 33 || !onDevice()) return
        main.post {
            try {
                val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
                if (Build.VERSION.SDK_INT >= 34) {
                    r.triggerModelDownload(
                        intent(tag),
                        mainExecutor,
                        object : ModelDownloadListener {
                            override fun onProgress(completedPercent: Int) {}
                            override fun onSuccess() = r.destroy()
                            override fun onScheduled() = r.destroy()
                            override fun onError(error: Int) = r.destroy()
                        },
                    )
                } else {
                    r.triggerModelDownload(intent(tag))
                    main.postDelayed({ r.destroy() }, 2000)
                }
            } catch (e: Exception) {
                send("error", e.message ?: "download failed")
            }
        }
    }

    private fun same(a: String, b: String): Boolean =
        a.replace('_', '-').equals(b.replace('_', '-'), ignoreCase = true) ||
            (b.isNotEmpty() && a.substringBefore('-').equals(b, ignoreCase = true))

    private fun intent(tag: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        if (tag.isNotEmpty()) putExtra(RecognizerIntent.EXTRA_LANGUAGE, tag)
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 5000L)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 5000L)
    }

    private fun start(tag: String) {
        main.post {
            if (!onDevice()) {
                send("error", "on-device recognition unavailable")
                send("end")
                return@post
            }
            stopNow()
            locale = tag
            misses = 0
            listening = true
            listen()
        }
    }

    /** Starts one phrase; [listener] starts the next while still listening. */
    private fun listen() {
        val r = recognizer ?: SpeechRecognizer.createOnDeviceSpeechRecognizer(context).also {
            it.setRecognitionListener(listener)
            recognizer = it
        }
        try {
            r.startListening(intent(locale))
        } catch (e: Exception) {
            send("error", e.message ?: "start failed")
            stopNow()
            send("end")
        }
    }

    private fun stop() = main.post { stopNow() }

    private fun stopNow() {
        listening = false
        recognizer?.let {
            try {
                it.cancel()
                it.destroy()
            } catch (_: Exception) {
            }
        }
        recognizer = null
    }

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}

        override fun onPartialResults(partialResults: Bundle?) {
            val text = partialResults
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull() ?: return
            if (listening) send("partial", text)
        }

        override fun onResults(results: Bundle?) {
            val text = results
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
            if (!listening) return
            misses = 0
            if (!text.isNullOrBlank()) send("final", text)
            // * One phrase per session: start the next while the mic is on.
            listen()
        }

        override fun onError(error: Int) {
            if (!listening) return
            if ((error == SpeechRecognizer.ERROR_NO_MATCH ||
                    error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) &&
                ++misses <= 3
            ) {
                // * Silence: Dart's 5 s timer decides when to stop.
                listen()
                return
            }
            send("error", "recognizer error $error")
            stopNow()
            send("end")
        }
    }
}
