package com.rennv.nimexxv2

import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.util.Rational
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val APP_INFO_CHANNEL = "com.rennv.nimexxv2/app_info"
        private const val DEVICE_CAST_CHANNEL = "com.rennv.nimexxv2/device_cast"
    }

    private var castChannel: MethodChannel? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var autoPipEnabled: Boolean = false
    private var pipAspectWidth: Int = 16
    private var pipAspectHeight: Int = 9

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_INFO_CHANNEL
        ).setMethodCallHandler { call, result ->
            if (call.method == "getAppVersion") {
                try {
                    val pm = applicationContext.packageManager
                    val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pm.getPackageInfo(
                            applicationContext.packageName,
                            PackageManager.PackageInfoFlags.of(0)
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        pm.getPackageInfo(applicationContext.packageName, 0)
                    }
                    val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        @Suppress("DEPRECATION")
                        info.versionCode.toLong()
                    }
                    result.success(
                        mapOf(
                            "versionName" to (info.versionName ?: "1.0.0"),
                            "buildNumber" to buildNumber
                        )
                    )
                } catch (e: Exception) {
                    result.error("VERSION_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_CAST_CHANNEL
        )
        castChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getLocalIpAddress" -> {
                    result.success(resolveLocalIpv4Address())
                }
                "acquireMulticastLock" -> {
                    result.success(acquireWifiMulticastLock())
                }
                "releaseMulticastLock" -> {
                    releaseWifiMulticastLock()
                    result.success(true)
                }
                "openCastSettings" -> {
                    result.success(openSystemCastSettings())
                }
                "isPipSupported" -> {
                    result.success(isPictureInPictureSupported())
                }
                "setAutoPip" -> {
                    autoPipEnabled = call.argument<Boolean>("enabled") ?: false
                    pipAspectWidth = (call.argument<Int>("aspectWidth") ?: 16).coerceAtLeast(1)
                    pipAspectHeight = (call.argument<Int>("aspectHeight") ?: 9).coerceAtLeast(1)
                    syncAutoPipParams()
                    result.success(true)
                }
                "enterPipMode" -> {
                    val w = (call.argument<Int>("aspectWidth") ?: pipAspectWidth).coerceAtLeast(1)
                    val h = (call.argument<Int>("aspectHeight") ?: pipAspectHeight).coerceAtLeast(1)
                    pipAspectWidth = w
                    pipAspectHeight = h
                    result.success(enterPip(w, h))
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // OS PiP is manual-only (explicit player action), so closing/leaving
        // the app never unexpectedly shrinks the entire UI into a PiP window.
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        castChannel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    override fun onDestroy() {
        releaseWifiMulticastLock()
        super.onDestroy()
    }

    private fun isPictureInPictureSupported(): Boolean {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun buildPipParams(width: Int, height: Int, autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val safeW = width.coerceAtLeast(1)
        val safeH = height.coerceAtLeast(1)
        val ratio = Rational(safeW, safeH)
        val builder = PictureInPictureParams.Builder().setAspectRatio(ratio)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Keep OS auto-enter disabled so exiting/closing app never auto-minimizes UI.
            builder.setAutoEnterEnabled(false)
        }
        return builder.build()
    }

    private fun syncAutoPipParams() {
        if (!isPictureInPictureSupported()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val params = buildPipParams(pipAspectWidth, pipAspectHeight, false)
                if (params != null) {
                    setPictureInPictureParams(params)
                }
            } catch (_: Exception) {
            }
        }
    }

    private fun enterPip(width: Int, height: Int): Boolean {
        if (!isPictureInPictureSupported() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        return try {
            val params = buildPipParams(width, height, false) ?: return false
            enterPictureInPictureMode(params)
        } catch (_: Exception) {
            false
        }
    }

    private fun acquireWifiMulticastLock(): Boolean {
        return try {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                ?: return false
            if (multicastLock == null) {
                multicastLock = wifiManager.createMulticastLock("nimexx_cast_lock").apply {
                    setReferenceCounted(false)
                }
            }
            if (multicastLock?.isHeld == false) {
                multicastLock?.acquire()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun releaseWifiMulticastLock() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun openSystemCastSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_CAST_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_WIFI_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun isPrivateLanIpv4(ip: String): Boolean {
        return ip.startsWith("192.168.") ||
            ip.startsWith("10.") ||
            RegExp172.matches(ip)
    }

    private object RegExp172 {
        private val regex = Regex("^172\\.(1[6-9]|2[0-9]|3[0-1])\\..*")
        fun matches(ip: String): Boolean = regex.matches(ip)
    }

    private fun resolveLocalIpv4Address(): String? {
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val activeNetwork = cm?.activeNetwork
            val props = if (activeNetwork != null) cm.getLinkProperties(activeNetwork) else null
            val candidates = props?.linkAddresses
                ?.mapNotNull { it.address as? Inet4Address }
                ?.filter { !it.isLoopbackAddress && !it.isLinkLocalAddress }
                ?.mapNotNull { it.hostAddress }
                ?: emptyList()
            val preferred = candidates.firstOrNull { isPrivateLanIpv4(it) }
            if (preferred != null) return preferred
            if (candidates.isNotEmpty()) return candidates.first()
        } catch (_: Exception) {
        }

        return try {
            val prioritized = mutableListOf<String>()
            val others = mutableListOf<String>()
            val ifaces = NetworkInterface.getNetworkInterfaces()
            while (ifaces != null && ifaces.hasMoreElements()) {
                val iface = ifaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val name = iface.name.lowercase()
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress) {
                        val ip = addr.hostAddress ?: continue
                        if (name.startsWith("wlan") || name.startsWith("ap") || name.startsWith("swlan")) {
                            prioritized.add(ip)
                        } else if (!name.startsWith("rmnet") && !name.startsWith("ccmni") && !name.startsWith("tun")) {
                            others.add(ip)
                        }
                    }
                }
            }
            prioritized.firstOrNull { isPrivateLanIpv4(it) }
                ?: prioritized.firstOrNull()
                ?: others.firstOrNull { isPrivateLanIpv4(it) }
                ?: others.firstOrNull()
        } catch (_: Exception) {
            null
        }
    }
}
