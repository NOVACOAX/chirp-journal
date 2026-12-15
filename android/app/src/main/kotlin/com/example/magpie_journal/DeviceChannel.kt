package com.magpiethebrand.journal

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * `chirp/device`: what the on-device AI needs to know about the phone.
 * `info` → {ram: total bytes, arm64: 64-bit ARM with dot product
 * instructions (what libchirp_ai is built for), free: bytes free for app
 * files, cactusOk: the Cactus engine can run}.
 */
class DeviceChannel(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "chirp/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(info())
                // Wi-Fi or another connection that isn't billed by the byte.
                "batteryLow" -> {
                    val bm = context.getSystemService(Context.BATTERY_SERVICE)
                        as android.os.BatteryManager
                    val pm = context.getSystemService(Context.POWER_SERVICE)
                        as android.os.PowerManager
                    val level = bm.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY)
                    result.success(pm.isPowerSaveMode || (!bm.isCharging && level in 0..19))
                }
                "unmetered" -> result.success(
                    !(context.getSystemService(Context.CONNECTIVITY_SERVICE)
                        as android.net.ConnectivityManager).isActiveNetworkMetered
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun info(): Map<String, Any> {
        val memory = ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager)
            .getMemoryInfo(memory)
        val dotProduct = try {
            File("/proc/cpuinfo").readText().contains("asimddp")
        } catch (e: Exception) {
            false
        }
        val arm64 = Build.SUPPORTED_ABIS.contains("arm64-v8a") && dotProduct
        return mapOf(
            "ram" to memory.totalMem,
            "arm64" to arm64,
            "free" to StatFs(context.filesDir.path).availableBytes,
            "cactusOk" to arm64,
        )
    }
}
