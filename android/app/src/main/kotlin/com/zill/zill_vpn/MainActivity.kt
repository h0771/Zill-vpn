package com.zill.zill_vpn

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.os.Build
import android.os.Bundle
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val ACTION_DISCONNECT = "com.zill.zill_vpn.DISCONNECT"
        const val CHANNEL_ID = "zill_vpn_status"
        const val NOTIF_ID = 7701
    }

    private var channel: MethodChannel? = null
    private var pendingDisconnect = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.action == ACTION_DISCONNECT) pendingDisconnect = true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == ACTION_DISCONNECT) {
            val ch = channel
            if (ch != null) ch.invokeMethod("disconnect", null) else pendingDisconnect = true
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zill/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "traffic" -> {
                    val uid = Process.myUid()
                    result.success(listOf(TrafficStats.getUidRxBytes(uid), TrafficStats.getUidTxBytes(uid)))
                }
                "vpnSettings" -> {
                    try {
                        startActivity(Intent("android.settings.VPN_SETTINGS").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "notifyConnected" -> {
                    val server = call.argument<String>("server") ?: ""
                    val since = call.argument<Number>("since")?.toLong() ?: System.currentTimeMillis()
                    showConnected(server, since)
                    result.success(null)
                }
                "notifyCancel" -> {
                    nm().cancel(NOTIF_ID)
                    result.success(null)
                }
                "pendingAction" -> {
                    val p = pendingDisconnect
                    pendingDisconnect = false
                    result.success(if (p) "disconnect" else null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun nm() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun showConnected(server: String, since: Long) {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 77)
        }
        if (Build.VERSION.SDK_INT >= 26) {
            nm().createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "حالة الاتصال", NotificationManager.IMPORTANCE_LOW).apply {
                    setShowBadge(false)
                }
            )
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags
        )
        val stop = PendingIntent.getActivity(
            this, 1,
            Intent(this, MainActivity::class.java).setAction(ACTION_DISCONNECT)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        val n = b.setSmallIcon(R.drawable.ic_stat_zill)
            .setContentTitle("ظِل VPN · متصل")
            .setContentText(if (server.isBlank()) "بياناتك محمية" else "$server · بياناتك محمية")
            .setColor(0xFFA855F7.toInt())
            .setOngoing(true)
            .setShowWhen(true)
            .setWhen(since)
            .setUsesChronometer(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "قطع الاتصال", stop).build())
            .build()
        nm().notify(NOTIF_ID, n)
    }
}
