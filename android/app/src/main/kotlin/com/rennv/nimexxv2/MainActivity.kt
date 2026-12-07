package com.rennv.nimexxv2

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.concurrent.Executors
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val APP_INFO_CHANNEL = "com.rennv.nimexxv2/app_info"
        private const val DEVICE_CAST_CHANNEL = "com.rennv.nimexxv2/device_cast"
        private const val PLATFORM_UTILS_CHANNEL = "com.rennv.nimexxv2/platform_utils"
        private const val MEDIA_CHANNEL_ID = "nimexx_media_controls"
        private const val MEDIA_NOTIF_ID = 4091
        private const val ACTION_MEDIA_CONTROL = "com.rennv.nimexxv2.ACTION_MEDIA_CONTROL"
        private const val EXTRA_MEDIA_ACTION = "media_action"
        const val WIDGET_PREFS = "nimexx_widget_prefs"
        const val WIDGET_KEY_TITLE = "widget_title"
        const val WIDGET_KEY_BODY = "widget_body"
    }

    private var castChannel: MethodChannel? = null
    private var platformChannel: MethodChannel? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var autoPipEnabled: Boolean = false
    private var pipAspectWidth: Int = 16
    private var pipAspectHeight: Int = 9
    private var mediaReceiverRegistered: Boolean = false
    private var pendingNotificationExtras: Map<String, String>? = null
    private var pendingDeepLinkUri: String? = null
    private var pendingAudioPermResult: MethodChannel.Result? = null
    private val REQ_RECORD_AUDIO = 9201

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureLaunchIntent(intent, notifyLiveChannel = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureLaunchIntent(intent, notifyLiveChannel = true)
    }

    private fun captureLaunchIntent(launchIntent: Intent?, notifyLiveChannel: Boolean) {
        if (launchIntent == null) return
        val deepLink = launchIntent.dataString?.takeIf { it.startsWith("nimexx://") }
        if (deepLink != null) {
            if (notifyLiveChannel && platformChannel != null) {
                platformChannel?.invokeMethod("onDeepLinkUri", deepLink)
            } else {
                pendingDeepLinkUri = deepLink
            }
        }

        val extrasBundle = launchIntent.extras ?: return
        val relevantKeys = listOf(
            "type",
            "openRoute",
            "endpoint",
            "animeEndpoint",
            "animeTitle",
            "episodeId",
            "episodeTitle",
            "thumbUrl",
            "senderId",
            "senderName",
            "senderAvatar",
            "peerId",
            "roomId",
            "fromUserId",
            "commentId",
            "partyCode",
        )
        val extracted = mutableMapOf<String, String>()
        for (key in relevantKeys) {
            val raw = extrasBundle.get(key)?.toString()?.trim()
            if (!raw.isNullOrEmpty()) {
                extracted[key] = raw
            }
        }
        if (extracted.isNotEmpty()) {
            if (notifyLiveChannel && platformChannel != null) {
                platformChannel?.invokeMethod("onNotificationExtras", extracted)
            } else {
                pendingNotificationExtras = extracted
            }
        }
    }

    private val mediaActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.getStringExtra(EXTRA_MEDIA_ACTION) ?: return
            platformChannel?.invokeMethod("onMediaAction", action)
        }
    }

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

        registerMediaActionReceiver()
        val pChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLATFORM_UTILS_CHANNEL
        )
        platformChannel = pChannel
        pChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppStorageDir" -> {
                    result.success(applicationContext.filesDir.absolutePath)
                }
                "getScreenBrightness" -> {
                    result.success(getCurrentWindowBrightness())
                }
                "setScreenBrightness" -> {
                    val level = call.argument<Double>("value") ?: -1.0
                    result.success(setCurrentWindowBrightness(level.toFloat()))
                }
                "getMediaVolume" -> {
                    result.success(getNormalizedMediaVolume())
                }
                "setMediaVolume" -> {
                    val level = (call.argument<Double>("value") ?: 0.5).toFloat()
                    result.success(setNormalizedMediaVolume(level))
                }
                "updateMediaNotification" -> {
                    val title = call.argument<String>("title") ?: "Nimexx"
                    val subtitle = call.argument<String>("subtitle") ?: ""
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val hasNext = call.argument<Boolean>("hasNext") ?: false
                    showPlaybackNotification(title, subtitle, isPlaying, hasNext)
                    result.success(true)
                }
                "clearMediaNotification" -> {
                    clearPlaybackNotification()
                    result.success(true)
                }
                "canUseBiometrics" -> {
                    result.success(canAuthenticateBiometrics())
                }
                "hasAudioPermission" -> {
                    result.success(hasRecordAudioPermission())
                }
                "requestAudioPermission" -> {
                    requestRecordAudioPermission(result)
                }
                "authenticateBiometric" -> {
                    val title = call.argument<String>("title") ?: "Buka Kunci Nimexx"
                    val subtitle = call.argument<String>("subtitle") ?: "Verifikasi identitas untuk melanjutkan"
                    authenticateWithBiometrics(title, subtitle, result)
                }
                "updateScheduleWidget" -> {
                    val title = call.argument<String>("title") ?: "Jadwal Anime Favorit"
                    val body = call.argument<String>("body") ?: "Tidak ada anime favorit yang tayang hari ini"
                    syncHomeScheduleWidget(title, body)
                    result.success(true)
                }
                "consumePendingLaunchPayload" -> {
                    val payload = mutableMapOf<String, Any?>()
                    if (pendingNotificationExtras != null) {
                        payload["extras"] = pendingNotificationExtras
                        pendingNotificationExtras = null
                    }
                    if (pendingDeepLinkUri != null) {
                        payload["deepLink"] = pendingDeepLinkUri
                        pendingDeepLinkUri = null
                    }
                    result.success(payload)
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
        clearPlaybackNotification()
        if (mediaReceiverRegistered) {
            try {
                unregisterReceiver(mediaActionReceiver)
            } catch (_: Exception) {
            }
            mediaReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun registerMediaActionReceiver() {
        if (mediaReceiverRegistered) return
        val filter = IntentFilter(ACTION_MEDIA_CONTROL)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(mediaActionReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(mediaActionReceiver, filter)
        }
        mediaReceiverRegistered = true
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_RECORD_AUDIO) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingAudioPermResult?.success(granted)
            pendingAudioPermResult = null
        }
    }

    private fun hasRecordAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestRecordAudioPermission(result: MethodChannel.Result) {
        if (hasRecordAudioPermission()) {
            result.success(true)
            return
        }
        pendingAudioPermResult?.success(false)
        pendingAudioPermResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            REQ_RECORD_AUDIO
        )
    }

    private fun getCurrentWindowBrightness(): Double {
        val current = window.attributes.screenBrightness
        if (current >= 0f) return current.toDouble().coerceIn(0.03, 1.0)
        try {
            val floatBright = Settings.System.getFloat(contentResolver, "screen_brightness_float", -1f)
            if (floatBright in 0f..1f) {
                return floatBright.toDouble().coerceIn(0.05, 1.0)
            }
        } catch (_: Exception) {
        }
        return try {
            val sysVal = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS)
            val maxScale = when {
                sysVal > 2047 -> 4095.0
                sysVal > 255 -> 2047.0
                else -> 255.0
            }
            (sysVal / maxScale).coerceIn(0.05, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun setCurrentWindowBrightness(level: Float): Boolean {
        return try {
            val lp = window.attributes
            lp.screenBrightness = if (level < 0f) {
                WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            } else {
                level.coerceIn(0.03f, 1.0f)
            }
            window.attributes = lp
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun getNormalizedMediaVolume(): Double {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return 0.5
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            (current.toDouble() / max.toDouble()).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun setNormalizedMediaVolume(level: Float): Boolean {
        return try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
            val target = (level.coerceIn(0f, 1f) * max).roundToInt().coerceIn(0, max)
            am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun showPlaybackNotification(
        title: String,
        subtitle: String,
        isPlaying: Boolean,
        hasNext: Boolean
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val existing = nm.getNotificationChannel(MEDIA_CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    MEDIA_CHANNEL_ID,
                    "Pemutar Video Nimexx",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Kontrol pemutaran mini-player di lockscreen dan panel notifikasi"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }

            val toggleIntent = Intent(ACTION_MEDIA_CONTROL).apply {
                setPackage(packageName)
                putExtra(EXTRA_MEDIA_ACTION, "play_pause")
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            val togglePending = PendingIntent.getBroadcast(this, 101, toggleIntent, flags)

            val openIntent = Intent(this, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(this, 100, openIntent, flags)

            val builder = Notification.Builder(this, MEDIA_CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(title)
                .setContentText(subtitle)
                .setContentIntent(openPending)
                .setOngoing(isPlaying)
                .setOnlyAlertOnce(true)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setStyle(Notification.MediaStyle().setShowActionsInCompactView(0))

            builder.addAction(
                Notification.Action.Builder(
                    if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if (isPlaying) "Jeda" else "Putar",
                    togglePending
                ).build()
            )

            if (hasNext) {
                val nextIntent = Intent(ACTION_MEDIA_CONTROL).apply {
                    setPackage(packageName)
                    putExtra(EXTRA_MEDIA_ACTION, "next")
                }
                val nextPending = PendingIntent.getBroadcast(this, 102, nextIntent, flags)
                builder.addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_media_next,
                        "Episode Berikutnya",
                        nextPending
                    ).build()
                )
            }

            nm.notify(MEDIA_NOTIF_ID, builder.build())
        } catch (_: Exception) {
        }
    }

    private fun clearPlaybackNotification() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(MEDIA_NOTIF_ID)
        } catch (_: Exception) {
        }
    }

    private fun canAuthenticateBiometrics(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        return try {
            val bm = getSystemService(BiometricManager::class.java) ?: return false
            val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                bm.canAuthenticate(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
            } else {
                @Suppress("DEPRECATION")
                bm.canAuthenticate()
            }
            res == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    private fun authenticateWithBiometrics(
        title: String,
        subtitle: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            result.success(false)
            return
        }
        try {
            var completed = false
            val executor = Executors.newSingleThreadExecutor()
            val builder = BiometricPrompt.Builder(this)
                .setTitle(title)
                .setSubtitle(subtitle)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
            } else {
                builder.setNegativeButton("Gunakan PIN", executor) { _, _ ->
                    if (!completed) {
                        completed = true
                        runOnUiThread { result.success(false) }
                    }
                }
            }

            val prompt = builder.build()
            prompt.authenticate(
                CancellationSignal(),
                executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                        if (!completed) {
                            completed = true
                            runOnUiThread { result.success(true) }
                        }
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                        if (!completed) {
                            completed = true
                            runOnUiThread { result.success(false) }
                        }
                    }
                }
            )
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun syncHomeScheduleWidget(title: String, body: String) {
        try {
            val prefs = getSharedPreferences(WIDGET_PREFS, Context.MODE_PRIVATE)
            prefs.edit()
                .putString(WIDGET_KEY_TITLE, title)
                .putString(WIDGET_KEY_BODY, body)
                .apply()

            val manager = AppWidgetManager.getInstance(this)
            val component = ComponentName(this, NimexxScheduleWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isNotEmpty()) {
                val updateIntent = Intent(this, NimexxScheduleWidgetProvider::class.java).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                }
                sendBroadcast(updateIntent)
            }
        } catch (_: Exception) {
        }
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
