package com.zill.zill_vpn

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_VPN = 7702
    }

    private var channel: MethodChannel? = null
    private var pendingStart: Pair<String, String>? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zill/native")
        channel = ch
        ZillVpnService.listener = { state, err ->
            channel?.invokeMethod("vpnState", mapOf("state" to state, "error" to err))
        }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "traffic" -> {
                    val uid = Process.myUid()
                    result.success(listOf(TrafficStats.getUidRxBytes(uid), TrafficStats.getUidTxBytes(uid)))
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    // روابط https بس (صفحة التنزيل أو GitHub)
                    if (!url.startsWith("https://")) { result.success(false) } else try {
                        startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "vpnSettings" -> {
                    try {
                        startActivity(Intent("android.settings.VPN_SETTINGS").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "vpnState" -> result.success(
                    mapOf(
                        "state" to ZillVpnService.state,
                        "error" to ZillVpnService.lastError,
                        "since" to ZillVpnService.connectedSince,
                    )
                )
                "vpnStart" -> {
                    val config = call.argument<String>("config") ?: ""
                    val server = call.argument<String>("server") ?: ""
                    askNotificationPermission()
                    // إذن الـVPN يُطلب هنا (وقت الاتصال) مو بفتح التطبيق.
                    val prep = VpnService.prepare(this)
                    if (prep == null) {
                        ZillVpnService.start(this, config, server)
                        result.success(true)
                    } else {
                        pendingStart = config to server
                        pendingResult = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(prep, REQ_VPN)
                    }
                }
                "vpnStop" -> {
                    ZillVpnService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_VPN) return
        val start = pendingStart
        val res = pendingResult
        pendingStart = null
        pendingResult = null
        if (resultCode == RESULT_OK && start != null) {
            ZillVpnService.start(this, start.first, start.second)
            res?.success(true)
        } else {
            res?.success(false)
        }
    }

    override fun onDestroy() {
        ZillVpnService.listener = null
        channel = null
        super.onDestroy()
    }

    private fun askNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 77)
        }
    }
}
