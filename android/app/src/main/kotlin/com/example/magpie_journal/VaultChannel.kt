package com.magpiethebrand.journal

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * `chirp/vault`: a copy of the vault key behind a strong fingerprint or
 * face, and a blank recents picture while the vault is open.
 *
 * The copy is sealed by an Android Keystore key (alias `chirp_vault_<uid>`)
 * that needs a strong biometric for every use and is destroyed when a new
 * one is enrolled. There is no fallback to the phone's PIN or pattern:
 * someone who knows the phone's PIN can't open the vault with it.
 */
class VaultChannel(private val activity: FragmentActivity, messenger: BinaryMessenger) {
    private val prefs = activity.getSharedPreferences("chirp_vault", Context.MODE_PRIVATE)

    init {
        MethodChannel(messenger, "chirp/vault").setMethodCallHandler { call, result ->
            val uid = call.argument<String>("uid") ?: ""
            when (call.method) {
                "available" -> result.success(available())
                "enable" -> {
                    val key = call.argument<ByteArray>("key")
                    if (uid.isEmpty() || key == null) result.success(false)
                    else enable(uid, key, result)
                }
                "unlock" -> unlock(uid, result)
                "disable" -> {
                    disable(uid)
                    result.success(null)
                }
                "setSecure" -> {
                    setSecure(call.argument<Boolean>("on") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun available(): Boolean =
        BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS

    private fun alias(uid: String) = "chirp_vault_$uid"

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun newKey(uid: String): SecretKey {
        val builder = KeyGenParameterSpec.Builder(
            alias(uid),
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // * Every use, strong biometric only (no PIN, pattern or password).
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(builder.build())
        return generator.generateKey()
    }

    private fun cipher(): Cipher = Cipher.getInstance("AES/GCM/NoPadding")

    private fun enable(uid: String, vaultKey: ByteArray, result: MethodChannel.Result) {
        val cipher = try {
            disable(uid)
            cipher().apply { init(Cipher.ENCRYPT_MODE, newKey(uid)) }
        } catch (e: Exception) {
            Log.w(TAG, "Could not make the vault fingerprint key", e)
            disable(uid)
            result.success(false)
            return
        }
        prompt(
            title = "Use fingerprint for your vault",
            negative = "Cancel",
            cipher = cipher,
            onDone = { authed ->
                val sealed = try {
                    authed?.doFinal(vaultKey)
                } catch (e: Exception) {
                    Log.w(TAG, "Could not seal the vault key", e)
                    null
                }
                if (sealed == null) {
                    disable(uid)
                    result.success(false)
                } else {
                    prefs.edit()
                        .putString("key_$uid", Base64.encodeToString(sealed, Base64.NO_WRAP))
                        .putString("iv_$uid", Base64.encodeToString(authed!!.iv, Base64.NO_WRAP))
                        .apply()
                    result.success(true)
                }
            },
        )
    }

    private fun unlock(uid: String, result: MethodChannel.Result) {
        val sealed = prefs.getString("key_$uid", null)
        val iv = prefs.getString("iv_$uid", null)
        if (uid.isEmpty() || sealed == null || iv == null) {
            result.success(null)
            return
        }
        val cipher = try {
            val key = keyStore().getKey(alias(uid), null) as SecretKey?
            if (key == null) {
                invalidated(uid, result)
                return
            }
            cipher().apply {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
            }
        } catch (e: KeyPermanentlyInvalidatedException) {
            invalidated(uid, result)
            return
        } catch (e: Exception) {
            Log.w(TAG, "Could not open the vault fingerprint key", e)
            result.success(null)
            return
        }
        prompt(
            title = "Open your vault",
            negative = "Use PIN",
            cipher = cipher,
            onDone = { authed ->
                if (authed == null) {
                    result.success(null)
                } else {
                    try {
                        result.success(authed.doFinal(Base64.decode(sealed, Base64.NO_WRAP)))
                    } catch (e: Exception) {
                        // * The copy is damaged: start again with the PIN.
                        Log.w(TAG, "Could not open the vault key copy", e)
                        invalidated(uid, result)
                    }
                }
            },
        )
    }

    private fun invalidated(uid: String, result: MethodChannel.Result) {
        disable(uid)
        result.error("invalidated", "The fingerprint key was destroyed", null)
    }

    /** Calls [onDone] once: the unlocked cipher, or null when cancelled. */
    private fun prompt(title: String, negative: String, cipher: Cipher, onDone: (Cipher?) -> Unit) {
        var answered = false
        fun answer(value: Cipher?) {
            if (answered) return
            answered = true
            onDone(value)
        }
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                answer(result.cryptoObject?.cipher)
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                answer(null)
            }
            // * onAuthenticationFailed: a finger that didn't match. The prompt
            // * stays open for another try.
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setNegativeButtonText(negative)
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .setConfirmationRequired(false)
            .build()
        try {
            BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
                .authenticate(info, BiometricPrompt.CryptoObject(cipher))
        } catch (e: Exception) {
            Log.w(TAG, "Could not show the fingerprint prompt", e)
            answer(null)
        }
    }

    private fun disable(uid: String) {
        if (uid.isEmpty()) return
        prefs.edit().remove("key_$uid").remove("iv_$uid").apply()
        try {
            keyStore().deleteEntry(alias(uid))
        } catch (e: Exception) {
            Log.w(TAG, "Could not delete the vault fingerprint key", e)
        }
    }

    private fun setSecure(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.setRecentsScreenshotEnabled(!on)
        } else if (on) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private companion object {
        const val TAG = "VaultChannel"
    }
}
