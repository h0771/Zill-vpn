package com.zill.zill_vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager.NameNotFoundException
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.IpPrefix
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import android.util.Log
import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.RoutePrefix
import io.nekohasekai.libbox.RoutePrefixIterator
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InterfaceAddress
import io.nekohasekai.libbox.NetworkInterface as BoxInterface
import io.nekohasekai.libbox.Notification as BoxNotification
import java.net.NetworkInterface as JavaInterface

/**
 * خدمة VPN مبنية على نواة sing-box (libbox).
 * Flutter يرسل إعداد sing-box جاهز (JSON) والخدمة تشغّله.
 */
class ZillVpnService : VpnService(), PlatformInterface, CommandServerHandler {

    companion object {
        private const val TAG = "ZillVpn"
        const val ACTION_START = "com.zill.zill_vpn.START"
        const val ACTION_STOP = "com.zill.zill_vpn.STOP"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_SERVER = "server"
        const val CHANNEL_ID = "zill_vpn_status"
        const val NOTIF_ID = 7701

        /** stopped | connecting | connected | stopping */
        @Volatile var state = "stopped"; private set
        @Volatile var lastError: String? = null; private set
        @Volatile var connectedSince = 0L; private set

        /** يستلم تغيّر الحالة (يُستدعى على الـmain thread). */
        var listener: ((String, String?) -> Unit)? = null

        private var setupDone = false
        private val main = Handler(Looper.getMainLooper())

        fun start(ctx: Context, config: String, server: String) {
            val i = Intent(ctx, ZillVpnService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_CONFIG, config)
                .putExtra(EXTRA_SERVER, server)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, ZillVpnService::class.java).setAction(ACTION_STOP))
        }

        private fun setup(ctx: Context) {
            if (setupDone) return
            val base = ctx.filesDir
            val work = File(base, "singbox").apply { mkdirs() }
            val tmp = ctx.cacheDir.apply { mkdirs() }
            Libbox.setup(SetupOptions().apply {
                basePath = base.path
                workingPath = work.path
                tempPath = tmp.path
                fixAndroidStack = Build.VERSION.SDK_INT >= 24 && Build.VERSION.SDK_INT <= 25
                logMaxLines = 300L
                debug = false
            })
            setupDone = true
        }
    }

    private var commandServer: CommandServer? = null
    private var fileDescriptor: ParcelFileDescriptor? = null
    private var serverName = ""
    /** كل أوامر الاتصال والقطع تمشي بالترتيب على thread واحد. */
    private val lifecycle = Executors.newSingleThreadExecutor { Thread(it, "zill-lifecycle") }
    /** مراقبة الشبكة على thread منفصل حتى ما نجمّد الواجهة. */
    private val netExec = Executors.newSingleThreadExecutor { Thread(it, "zill-net") }
    /** رقم الجلسة: أي نتيجة من جلسة قديمة تنهمل. */
    @Volatile private var generation = 0

    private val connectivity by lazy { getSystemService(ConnectivityManager::class.java) }
    private var defaultNetwork: Network? = null
    private var ifaceListener: InterfaceUpdateListener? = null
    private val netCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) { defaultNetwork = network; netExec.execute { pushDefault() } }
        override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) {
            if (network == defaultNetwork) netExec.execute { pushDefault() }
        }
        override fun onLost(network: Network) {
            if (network == defaultNetwork) { defaultNetwork = null; netExec.execute { pushDefault() } }
        }
    }
    private var netCallbackRegistered = false

    // ------------------------------------------------------------ دورة الحياة

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> { stopVpn(null); return START_NOT_STICKY }
            ACTION_START -> {
                val config = intent.getStringExtra(EXTRA_CONFIG)
                serverName = intent.getStringExtra(EXTRA_SERVER) ?: ""
                startForegroundCompat(notification("جاري الاتصال…", 0L))
                if (config.isNullOrBlank()) { stopVpn("الإعداد فارغ"); return START_NOT_STICKY }
                startVpn(config)
            }
            else -> {
                // أُعيد تشغيلها من النظام (always-on) بدون إعداد: نوقف بهدوء.
                startForegroundCompat(notification("جاري الاتصال…", 0L))
                stopVpn(null)
            }
        }
        return START_NOT_STICKY
    }

    override fun onRevoke() = stopVpn("أوقف النظام الـVPN (تطبيق VPN ثاني اشتغل؟)")

    override fun onDestroy() {
        generation++
        lifecycle.shutdown()
        netExec.shutdown()
        closeAll()
        super.onDestroy()
    }

    private fun setState(s: String, err: String? = null) {
        state = s
        lastError = err
        main.post { listener?.invoke(s, err) }
    }

    private fun startVpn(config: String) {
        val gen = ++generation
        setState("connecting")
        lifecycle.execute {
            closeAll() // أي جلسة سابقة تنغلق قبل الجديدة
            if (gen != generation) return@execute
            try {
                setup(applicationContext)
                Libbox.checkConfig(config)
                registerNetwork()
                val server = Libbox.newCommandServer(this, this)
                commandServer = server
                server.start()
                server.startOrReloadService(config, OverrideOptions())
                if (gen != generation) return@execute
                // النفق انفتح؛ هسه نتأكد إن الإنترنت يعبر فعلاً قبل ما نگول «متصل»
                setState("verifying")
                if (!internetWorks(config)) {
                    if (gen == generation) main.post { stopVpn("الخادم ما يرد. جرّب خادم ثاني أو تأكد من الرابط.") }
                    return@execute
                }
                if (gen != generation) return@execute
                connectedSince = System.currentTimeMillis()
                setState("connected")
                nm().notify(NOTIF_ID, notification(null, connectedSince))
            } catch (e: Throwable) {
                Log.e(TAG, "start failed", e)
                if (gen == generation) main.post { stopVpn(friendly(e)) }
            }
        }
    }

    /** طلب صغير (204) عبر البروكسي المحلي بالنواة (probe-in)، يعني نفس طريق المستخدم بالضبط. */
    private fun internetWorks(config: String): Boolean {
        val port = Regex("\"probe-in\"[^}]*\"listen_port\"\\s*:\\s*(\\d+)").find(config)
            ?.groupValues?.get(1)?.toIntOrNull() ?: return true // إعداد قديم بلا probe: لا نمنع الاتصال
        val proxy = java.net.Proxy(java.net.Proxy.Type.HTTP, java.net.InetSocketAddress("127.0.0.1", port))
        val probes = listOf(
            "https://cp.cloudflare.com/generate_204",
            "https://www.google.com/generate_204",
        )
        repeat(3) { attempt ->
            for (u in probes) {
                try {
                    val c = URL(u).openConnection(proxy) as HttpURLConnection
                    c.connectTimeout = 6000
                    c.readTimeout = 6000
                    c.instanceFollowRedirects = false
                    c.useCaches = false
                    val code = c.responseCode
                    c.disconnect()
                    if (code == 204 || code == 200) return true
                } catch (e: Exception) {
                    Log.w(TAG, "probe $u: ${e.message}")
                }
            }
            if (attempt < 2) Thread.sleep(700)
        }
        return false
    }

    private fun stopVpn(err: String?) {
        val gen = ++generation
        setState("stopping", err)
        lifecycle.execute {
            closeAll()
            connectedSince = 0L
            main.post {
                if (gen != generation) return@post // انطلب اتصال جديد بعد القطع
                setState("stopped", err)
                if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
                else @Suppress("DEPRECATION") stopForeground(true)
                stopSelf()
            }
        }
    }

    @Synchronized
    private fun closeAll() {
        commandServer?.let {
            runCatching { it.closeService() }
            runCatching { it.close() }
        }
        commandServer = null
        runCatching { fileDescriptor?.close() }
        fileDescriptor = null
        if (netCallbackRegistered) {
            runCatching { connectivity.unregisterNetworkCallback(netCallback) }
            netCallbackRegistered = false
        }
    }

    private fun friendly(e: Throwable): String {
        val m = e.message ?: e.toString()
        return when {
            m.contains("missing vpn permission") -> "ما عندنا إذن الـVPN"
            m.contains("decode config") || m.contains("json") -> "إعداد الخادم غلط: $m"
            else -> m
        }
    }

    // ------------------------------------------------------------ الإشعار

    private fun nm() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun startForegroundCompat(n: Notification) {
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun notification(status: String?, since: Long): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            nm().createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "حالة الاتصال", NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) }
            )
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ZillVpnService::class.java).setAction(ACTION_STOP), flags
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL_ID) else Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_zill)
            .setColor(0xFFA855F7.toInt())
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "قطع الاتصال", stop).build())
        if (status != null) {
            b.setContentTitle("ظِل VPN").setContentText(status)
        } else {
            b.setContentTitle("ظِل VPN · متصل")
                .setContentText(if (serverName.isBlank()) "بياناتك محمية" else "$serverName · بياناتك محمية")
                .setShowWhen(true).setWhen(since).setUsesChronometer(true)
        }
        return b.build()
    }

    // ------------------------------------------------------------ مراقبة الشبكة

    private fun registerNetwork() {
        if (netCallbackRegistered) return
        defaultNetwork = connectivity.activeNetwork
        if (Build.VERSION.SDK_INT >= 28) {
            // شبكة الإنترنت الحقيقية (مو الـVPN نفسه)
            connectivity.requestNetwork(
                android.net.NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                    .build(),
                netCallback, main
            )
        } else {
            connectivity.registerDefaultNetworkCallback(netCallback)
        }
        netCallbackRegistered = true
    }

    private fun pushDefault() {
        val l = ifaceListener ?: return
        val net = defaultNetwork
        if (net == null) { l.updateDefaultInterface("", -1, false, false); return }
        for (i in 0 until 10) {
            val lp = connectivity.getLinkProperties(net)
            val name = lp?.interfaceName
            if (name != null) {
                val idx = runCatching { JavaInterface.getByName(name).index }.getOrNull()
                if (idx != null) { l.updateDefaultInterface(name, idx, false, false); return }
            }
            Thread.sleep(100)
        }
    }

    // ------------------------------------------------------------ PlatformInterface

    override fun usePlatformAutoDetectInterfaceControl() = true
    override fun autoDetectInterfaceControl(fd: Int) { protect(fd) }

    override fun openTun(options: TunOptions): Int {
        if (prepare(this) != null) error("android: missing vpn permission")
        val b = Builder().setSession("ظِل VPN").setMtu(options.mtu)
        if (Build.VERSION.SDK_INT >= 29) b.setMetered(false)

        val v4 = options.inet4Address.toList()
        val v6 = options.inet6Address.toList()
        v4.forEach { b.addAddress(it.address(), it.prefix()) }
        v6.forEach { b.addAddress(it.address(), it.prefix()) }

        if (options.autoRoute) {
            if (options.dnsMode?.value != Libbox.DNSModeDisabled) {
                runCatching { options.dnsServerAddress.toStrings().forEach { b.addDnsServer(it) } }
            }
            if (Build.VERSION.SDK_INT >= 33) {
                val r4 = options.inet4RouteAddress.toList()
                if (r4.isNotEmpty()) r4.forEach { b.addRoute(it.toIpPrefix()) }
                else if (v4.isNotEmpty()) b.addRoute("0.0.0.0", 0)
                val r6 = options.inet6RouteAddress.toList()
                if (r6.isNotEmpty()) r6.forEach { b.addRoute(it.toIpPrefix()) }
                else if (v6.isNotEmpty()) b.addRoute("::", 0)
                options.inet4RouteExcludeAddress.toList().forEach { b.excludeRoute(it.toIpPrefix()) }
                options.inet6RouteExcludeAddress.toList().forEach { b.excludeRoute(it.toIpPrefix()) }
            } else {
                options.inet4RouteRange.toList().forEach { b.addRoute(it.address(), it.prefix()) }
                options.inet6RouteRange.toList().forEach { b.addRoute(it.address(), it.prefix()) }
            }
            options.includePackage.toStrings().forEach {
                try { b.addAllowedApplication(it) } catch (_: NameNotFoundException) {}
            }
            options.excludePackage.toStrings().forEach {
                try { b.addDisallowedApplication(it) } catch (_: NameNotFoundException) {}
            }
        }
        val pfd = b.establish() ?: error("android: the application is not prepared or is revoked")
        fileDescriptor = pfd
        return pfd.fd
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        ifaceListener = listener
        pushDefault()
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        ifaceListener = null
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val javaIfs = runCatching { JavaInterface.getNetworkInterfaces().toList() }.getOrDefault(emptyList())
        val out = mutableListOf<BoxInterface>()
        for (network in connectivity.allNetworks) {
            val lp = connectivity.getLinkProperties(network) ?: continue
            val caps = connectivity.getNetworkCapabilities(network) ?: continue
            val name = lp.interfaceName ?: continue
            val ji = javaIfs.find { it.name == name } ?: continue
            out += BoxInterface().apply {
                setName(name)
                index = ji.index
                mtu = runCatching { ji.mtu }.getOrDefault(0)
                addresses = StrIter(ji.interfaceAddresses.map { it.toPrefix() })
                var f = 0
                if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) f = OsConstants.IFF_UP or OsConstants.IFF_RUNNING
                if (ji.isLoopback) f = f or OsConstants.IFF_LOOPBACK
                if (ji.isPointToPoint) f = f or OsConstants.IFF_POINTOPOINT
                if (ji.supportsMulticast()) f = f or OsConstants.IFF_MULTICAST
                flags = f
                type = when {
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Libbox.InterfaceTypeWIFI
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Libbox.InterfaceTypeCellular
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Libbox.InterfaceTypeEthernet
                    else -> Libbox.InterfaceTypeOther
                }
                dnsServer = StrIter(lp.dnsServers.mapNotNull { it.hostAddress })
                gateway = StrIter(lp.routes.filter { it.destination.prefixLength == 0 }
                    .mapNotNull { it.gateway }.filterNot { it.isAnyLocalAddress }.mapNotNull { it.hostAddress })
                metered = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            }
        }
        return IfIter(out)
    }

    override fun findConnectionOwner(p: Int, sa: String, sp: Int, da: String, dp: Int): ConnectionOwner =
        error("not supported")

    override fun localDNSTransport(): LocalDNSTransport? = null
    override fun underNetworkExtension() = false
    override fun underAppStore() = false
    override fun includeAllNetworks() = false
    override fun clearDNSCache() {}
    override fun readWIFIState(): WIFIState = WIFIState("", "")
    override fun sendNotification(notification: BoxNotification) {}
    override fun cancelNotification(identifier: String, typeID: Int) {}
    override fun startNeighborMonitor(listener: NeighborUpdateListener) {}
    override fun closeNeighborMonitor(listener: NeighborUpdateListener) {}
    override fun registerMyInterface(name: String) {}
    override fun usePlatformShell() = false
    override fun checkPlatformShell() = error("not supported")
    override fun openShellSession(user: PlatformUser, command: String, environ: StringIterator, term: String, rows: Int, cols: Int): ShellSession =
        error("not supported")
    override fun lookupUser(username: String): PlatformUser = error("not supported")
    override fun lookupSFTPServer(): String = error("not supported")
    override fun readSystemSSHHostKey(): String = error("not supported")
    override fun tailscaleHostname(): String = "${Build.MANUFACTURER} ${Build.MODEL}"
    override fun usePlatformBridge() = false
    override fun createBridge(options: BridgeOptions): BridgeSession = error("not supported")

    // ------------------------------------------------------------ CommandServerHandler

    override fun serviceStop() { main.post { stopVpn(null) } }
    override fun serviceReload() {}
    override fun getSystemProxyStatus(): SystemProxyStatus = SystemProxyStatus()
    override fun setSystemProxyEnabled(enabled: Boolean) {}
    override fun triggerNativeCrash() {}
    override fun writeDebugMessage(message: String) { Log.d(TAG, message) }
    override fun connectSSHAgent(): Int = error("not supported")

    // ------------------------------------------------------------ أدوات

    private fun RoutePrefixIterator.toList(): List<RoutePrefix> {
        val l = mutableListOf<RoutePrefix>()
        while (hasNext()) l += next()
        return l
    }

    private fun StringIterator.toStrings(): List<String> {
        val l = mutableListOf<String>()
        while (hasNext()) l += next()
        return l
    }

    private fun RoutePrefix.toIpPrefix() = IpPrefix(InetAddress.getByName(address()), prefix())

    private fun InterfaceAddress.toPrefix(): String =
        if (address is Inet6Address) "${Inet6Address.getByAddress(address.address).hostAddress}/$networkPrefixLength"
        else "${address.hostAddress}/$networkPrefixLength"

    private class StrIter(list: List<String>) : StringIterator {
        private val it = list.iterator()
        private val n = list.size
        override fun hasNext() = it.hasNext()
        override fun next(): String = it.next()
        override fun len() = n
    }

    private class IfIter(list: List<BoxInterface>) : NetworkInterfaceIterator {
        private val it = list.iterator()
        override fun hasNext() = it.hasNext()
        override fun next(): BoxInterface = it.next()
    }
}
