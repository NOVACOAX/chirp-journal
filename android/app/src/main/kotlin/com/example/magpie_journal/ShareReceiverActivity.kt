package com.magpiethebrand.journal

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.webkit.MimeTypeMap
import java.io.File
import java.util.concurrent.Executors

/**
 * Takes what another app shares to Chirp. A share starts its activity in
 * the sending app's task, so this invisible one copies the shared files
 * (its permission to read them ends when it finishes), then hands them to
 * the one MainActivity, which ShareChannel passes on to Dart.
 */
class ShareReceiverActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val incoming = intent
        if (savedInstanceState != null ||
            incoming.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        ) {
            finish()
            return
        }
        val app = applicationContext
        worker.execute {
            val shared = copyShare(app, incoming)
            runOnUiThread {
                if (shared != null) {
                    startActivity(
                        Intent(this, MainActivity::class.java).apply {
                            action = ShareChannel.ACTION_SHARED
                            addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
                            )
                            putExtras(shared)
                        },
                    )
                }
                finish()
            }
        }
    }

    companion object {
        private val worker = Executors.newSingleThreadExecutor()

        /** Copies the share into the cache; null when it held nothing. */
        fun copyShare(context: Context, intent: Intent): Bundle? {
            val action = intent.action
            if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) {
                return null
            }
            val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            val subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()
            val uris = streams(intent, action == Intent.ACTION_SEND_MULTIPLE)

            val dir = File(context.cacheDir, "shared").apply { mkdirs() }
            val paths = ArrayList<String>()
            val mimes = ArrayList<String>()
            var failed = 0
            val stamp = System.currentTimeMillis()
            uris.forEachIndexed { i, uri ->
                try {
                    val mime = context.contentResolver.getType(uri) ?: intent.type ?: ""
                    val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "bin"
                    val out = File(dir, "${stamp}_$i.$ext")
                    context.contentResolver.openInputStream(uri).use { input ->
                        requireNotNull(input)
                        out.outputStream().use { input.copyTo(it) }
                    }
                    paths.add(out.path)
                    mimes.add(mime)
                } catch (e: Exception) {
                    failed++
                }
            }
            if (text.isNullOrBlank() && subject.isNullOrBlank() && paths.isEmpty() && failed == 0) {
                return null
            }
            return Bundle().apply {
                putString(ShareChannel.EXTRA_TEXT, text)
                putString(ShareChannel.EXTRA_SUBJECT, subject)
                putStringArrayList(ShareChannel.EXTRA_PATHS, paths)
                putStringArrayList(ShareChannel.EXTRA_MIMES, mimes)
                putInt(ShareChannel.EXTRA_FAILED, failed)
            }
        }

        @Suppress("DEPRECATION")
        private fun streams(intent: Intent, multiple: Boolean): List<Uri> {
            val found = mutableListOf<Uri>()
            if (multiple) {
                val list = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                list?.let { found.addAll(it) }
            } else {
                val one = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                }
                one?.let { found.add(it) }
            }
            if (found.isEmpty()) {
                val clip = intent.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { found.add(it) }
                }
            }
            return found
        }
    }
}
