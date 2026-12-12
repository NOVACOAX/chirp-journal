package com.magpiethebrand.journal

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The `chirp/share` channel: hands a share that ShareReceiverActivity
 * copied to Dart (lib/services/share_intake.dart), once. Dart asks for one
 * that opened the app with `initialShare`; later ones it gets as `shared`.
 */
class ShareChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "chirp/share")
    private var held: Map<String, Any?>? = null
    private var dartReady = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "initialShare") {
                dartReady = true
                result.success(held)
                held = null
            } else {
                result.notImplemented()
            }
        }
    }

    /** Reads a share from [intent], then clears it so it's read once. */
    fun handle(intent: Intent?) {
        if (intent == null || intent.action != ACTION_SHARED) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val paths = intent.getStringArrayListExtra(EXTRA_PATHS) ?: arrayListOf()
        val mimes = intent.getStringArrayListExtra(EXTRA_MIMES) ?: arrayListOf()
        val payload = mapOf(
            "text" to intent.getStringExtra(EXTRA_TEXT),
            "subject" to intent.getStringExtra(EXTRA_SUBJECT),
            "files" to paths.mapIndexed { i, p ->
                mapOf("path" to p, "mime" to mimes.getOrElse(i) { "" })
            },
            "failed" to intent.getIntExtra(EXTRA_FAILED, 0),
        )
        intent.action = null
        intent.replaceExtras(null as android.os.Bundle?)
        if (dartReady) channel.invokeMethod("shared", payload) else held = payload
    }

    companion object {
        const val ACTION_SHARED = "com.magpiethebrand.journal.SHARED"
        const val EXTRA_TEXT = "chirp.share.text"
        const val EXTRA_SUBJECT = "chirp.share.subject"
        const val EXTRA_PATHS = "chirp.share.paths"
        const val EXTRA_MIMES = "chirp.share.mimes"
        const val EXTRA_FAILED = "chirp.share.failed"
    }
}
