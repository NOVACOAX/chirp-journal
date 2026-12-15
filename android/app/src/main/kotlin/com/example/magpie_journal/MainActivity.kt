package com.magpiethebrand.journal

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var share: ShareChannel? = null

    /**
     * Recreated after Android stopped the app: the intent is the one that
     * first opened it, so a share in it was already handled.
     */
    private var restored = false

    override fun onCreate(savedInstanceState: Bundle?) {
        restored = savedInstanceState != null
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        VideoChannel(applicationContext, messenger)
        DictationChannel(applicationContext, messenger)
        DeviceChannel(applicationContext, messenger)
        VaultChannel(this, messenger)
        share = ShareChannel(messenger).also { if (!restored) it.handle(intent) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        share?.handle(intent)
    }
}
