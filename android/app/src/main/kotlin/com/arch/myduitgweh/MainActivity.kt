package com.arch.myduitgweh

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.FileReader

class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val PERF_CHANNEL = "com.myduitgweh/performance"
        const val SHARE_CHANNEL = "com.myduitgweh/share_intent"
    }

    private var shareChannel: MethodChannel? = null
    private var pendingSharedPaths: List<String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent, notifyFlutter = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent, notifyFlutter = true)
    }

    private fun handleShareIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent == null) return
        val action = intent.action ?: return
        val type = intent.type ?: return
        if (!type.startsWith("image/")) return

        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (uri != null) uris.add(uri)
        } else if (action == Intent.ACTION_SEND_MULTIPLE) {
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (list != null) uris.addAll(list)
        }

        if (uris.isEmpty()) return

        val copiedPaths = mutableListOf<String>()
        val ts = System.currentTimeMillis()
        uris.forEachIndexed { idx, uri ->
            try {
                contentResolver.openInputStream(uri)?.use { input ->
                    val outFile = File(cacheDir, "shared_receipt_${ts}_$idx.jpg")
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                    copiedPaths.add(outFile.absolutePath)
                }
            } catch (_: Exception) {}
        }

        if (copiedPaths.isEmpty()) return

        if (notifyFlutter && shareChannel != null) {
            shareChannel?.invokeMethod("onSharedImages", copiedPaths)
        } else {
            pendingSharedPaths = copiedPaths
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ── EventChannel: Kirim notif real-time ke Flutter ──
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NotifListenerService.EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                    NotifListenerService.eventSink.set(sink)
                }
                override fun onCancel(arguments: Any?) {
                    NotifListenerService.eventSink.set(null)
                }
            })

        // ── MethodChannel: Kontrol ON/OFF & cek permission dari Flutter ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NotifListenerService.METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        NotifListenerService.isEnabled = enabled
                        result.success(null)
                    }
                    "isAccessGranted" -> {
                        result.success(NotifListenerService.isNotificationAccessGranted(this))
                    }
                    "openSettings" -> {
                        NotifListenerService.openNotificationAccessSettings(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // ── MethodChannel: Profiling Hardware & Performa Perangkat ──
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PERF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDevicePerformanceInfo" -> {
                        try {
                            val info = getDevicePerformanceInfo()
                            result.success(info)
                        } catch (e: Exception) {
                            result.error("PERF_ERROR", e.localizedMessage, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ── MethodChannel: Share Bukti Transfer / QRIS ke Flutter ──
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedImages" -> {
                    val paths = pendingSharedPaths
                    pendingSharedPaths = null
                    result.success(paths)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getDevicePerformanceInfo(): Map<String, Any> {
        val actManager = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        actManager?.getMemoryInfo(memInfo)

        val totalRamMb = (memInfo.totalMem / (1024 * 1024)).toInt()
        val isLowRam = actManager?.isLowRamDevice ?: false
        val cores = Runtime.getRuntime().availableProcessors()

        val hardware = Build.HARDWARE?.lowercase() ?: ""
        val board = Build.BOARD?.lowercase() ?: ""
        val socModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Build.SOC_MODEL?.lowercase() ?: ""
        } else {
            ""
        }

        // Baca Hardware dari /proc/cpuinfo bila tersedia
        var cpuHardware = ""
        try {
            val file = File("/proc/cpuinfo")
            if (file.exists()) {
                BufferedReader(FileReader(file)).use { reader ->
                    var line: String?
                    while (reader.readLine().also { line = it } != null) {
                        val trimmed = line!!.trim()
                        if (trimmed.startsWith("Hardware", ignoreCase = true)) {
                            cpuHardware = trimmed.substringAfter(":").trim().lowercase()
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        // Deteksi SoC kelas Mid-Low (Helio G90/G90T/G85/G80/G70/P-series, Snapdragon 4xx/665/680, Unisoc, Exynos budget)
        val combinedChipInfo = "$hardware $board $socModel $cpuHardware"
        val isMidLowChip = combinedChipInfo.contains("mt6785") || // MediaTek Helio G90 / G90T / G95
                combinedChipInfo.contains("mt6768") || // Helio G80 / G85
                combinedChipInfo.contains("mt6769") || // Helio G88
                combinedChipInfo.contains("mt6765") || // Helio G35 / P35
                combinedChipInfo.contains("mt6762") || // Helio G25 / P22
                combinedChipInfo.contains("mt6771") || // Helio P60 / P70
                combinedChipInfo.contains("mt6789") || // Helio G99
                combinedChipInfo.contains("sm6115") || // Snapdragon 662
                combinedChipInfo.contains("sm6225") || // Snapdragon 680
                combinedChipInfo.contains("sdm665") || // Snapdragon 665
                combinedChipInfo.contains("sdm4") || // Snapdragon 4xx series
                combinedChipInfo.contains("sm4") || // Snapdragon 4 Gen series
                combinedChipInfo.contains("ums9230") || // Unisoc T606/T616
                combinedChipInfo.contains("ums512") || // Unisoc Tiger T610/T618
                combinedChipInfo.contains("t606") ||
                combinedChipInfo.contains("t616") ||
                combinedChipInfo.contains("exynos7") || // Samsung Exynos 7
                combinedChipInfo.contains("exynos850") || // Exynos 850
                combinedChipInfo.contains("exynos9611") // Exynos 9611

        // Perangkat dikategorikan Mid-to-Low bila:
        // 1. OS menandai isLowRamDevice (Android Go / budget device), ATAU
        // 2. Total RAM fisik <= 4300 MB (HP 4GB RAM atau kurang), ATAU
        // 3. Chipset terdeteksi kelas mid-low DAN total RAM <= 6144 MB (6GB RAM)
        val isLowMidEnd = isLowRam || totalRamMb <= 4300 || (isMidLowChip && totalRamMb <= 6144)

        var detectedChipName = "Standar"
        if (combinedChipInfo.contains("mt6785")) detectedChipName = "MediaTek Helio G90/G90T"
        else if (combinedChipInfo.contains("mt6768") || combinedChipInfo.contains("mt6769")) detectedChipName = "MediaTek Helio G80/G85"
        else if (combinedChipInfo.contains("mt6789")) detectedChipName = "MediaTek Helio G99"
        else if (combinedChipInfo.contains("mt6765") || combinedChipInfo.contains("mt6762")) detectedChipName = "MediaTek Helio G35/G25"
        else if (combinedChipInfo.contains("sm6225") || combinedChipInfo.contains("sm6115") || combinedChipInfo.contains("sdm665")) detectedChipName = "Snapdragon 6-Series"
        else if (combinedChipInfo.contains("sdm4") || combinedChipInfo.contains("sm4")) detectedChipName = "Snapdragon 4-Series"
        else if (combinedChipInfo.contains("ums9230") || combinedChipInfo.contains("t606") || combinedChipInfo.contains("t616")) detectedChipName = "Unisoc T-Series"
        else if (combinedChipInfo.contains("exynos850") || combinedChipInfo.contains("exynos9611")) detectedChipName = "Samsung Exynos"
        else if (totalRamMb <= 4300) detectedChipName = "Entry-Level SoC ($totalRamMb MB RAM)"

        return mapOf(
            "totalRamMb" to totalRamMb,
            "isLowRam" to isLowRam,
            "cores" to cores,
            "hardware" to hardware,
            "board" to board,
            "socModel" to socModel,
            "isLowMidEnd" to isLowMidEnd,
            "detectedChipName" to detectedChipName,
            "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}"
        )
    }
}

