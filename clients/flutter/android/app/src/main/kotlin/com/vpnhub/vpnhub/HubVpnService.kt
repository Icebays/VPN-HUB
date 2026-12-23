package com.vpnhub.vpnhub

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * System VPN: packets from the TUN interface go through hev-socks5-tunnel
 * into the sing-box process (shipped as libsingbox.so), which talks to the
 * hub. The app itself is excluded from the VPN so sing-box's own traffic
 * goes out directly.
 */
class HubVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.vpnhub.vpnhub.START"
        const val ACTION_STOP = "com.vpnhub.vpnhub.STOP"

        /** Extras: "until" (epoch ms, 0 = until the router is gone), "hosts". */
        const val ACTION_PAUSE = "com.vpnhub.vpnhub.PAUSE"
        const val ACTION_RESUME = "com.vpnhub.vpnhub.RESUME"
        private const val TAG = "VpnHub"
        private const val CHANNEL = "vpn"
        private const val NOTIFY_ID = 1

        fun coreDir(ctx: Context) = File(ctx.filesDir, "core").apply { mkdirs() }
        fun configFile(ctx: Context) = File(coreDir(ctx), "config.json")
    }

    private var tun: ParcelFileDescriptor? = null
    private var core: Process? = null
    private var tunnelStarted = false
    @Volatile private var stopping = false
    /** When the core died unexpectedly (restarted while under the limit). */
    private val coreDeaths = ArrayDeque<Long>()
    private val logTail = ArrayDeque<String>()

    // ---- pause ----
    // While paused the tunnel is down but the service stays in the
    // foreground (notification with "resume"), so it resumes on time even
    // when the app has been closed.
    private val main = Handler(Looper.getMainLooper())
    private var paused = false
    private var pausedUntil = 0L
    private var routerHosts: List<String> = emptyList()
    private var routerMisses = 0
    private var netCallback: ConnectivityManager.NetworkCallback? = null
    private val resumeTask = Runnable { resume() }
    private val routerTask = object : Runnable {
        override fun run() {
            if (!paused || pausedUntil != 0L) return
            thread(name = "vpnhub-router-probe") {
                val here = routerHosts.any { probeRouter(it) }
                main.post {
                    if (!paused) return@post
                    routerMisses = if (here) 0 else routerMisses + 1
                    // Two misses in a row: the device has left the router's network.
                    if (routerMisses >= 2) resume() else main.postDelayed(this, if (here) 30_000L else 5_000L)
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Language.load(this)
        when (intent?.action) {
            ACTION_STOP -> {
                if (paused) endPause() else stopVpn(null)
                return START_NOT_STICKY
            }
            ACTION_PAUSE -> {
                pause(intent.getLongExtra("until", 0L), intent.getStringArrayExtra("hosts")?.toList() ?: emptyList())
                return START_STICKY
            }
            ACTION_RESUME -> {
                if (paused) resume()
                return START_STICKY
            }
            else -> {
                if (paused) clearPause()
                startForegroundCompat()
                if (core == null) {
                    stopping = false
                    CoreState.set("connecting")
                    thread(name = "vpnhub-start") { startVpn() }
                } else {
                    // New profile (ports rotated...): swap the core, keep the tunnel.
                    thread(name = "vpnhub-reload") { restartCore("reload") }
                }
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        stopVpn(null)
    }

    override fun onDestroy() {
        clearPause()
        stopVpn(null)
        super.onDestroy()
    }

    private fun pause(until: Long, hosts: List<String>) {
        teardown()
        paused = true
        pausedUntil = until
        routerHosts = hosts
        routerMisses = 0
        main.removeCallbacks(resumeTask)
        main.removeCallbacks(routerTask)
        if (until > 0) {
            main.postDelayed(resumeTask, maxOf(0L, until - System.currentTimeMillis()))
        } else {
            main.postDelayed(routerTask, 30_000L)
            watchNetwork()
        }
        notifyPaused()
        CoreState.set("paused")
    }

    private fun resume() {
        clearPause()
        stopping = false
        startForegroundCompat()
        if (core == null) {
            CoreState.set("connecting")
            thread(name = "vpnhub-start") { startVpn() }
        }
    }

    private fun clearPause() {
        paused = false
        main.removeCallbacks(resumeTask)
        main.removeCallbacks(routerTask)
        netCallback?.let {
            try {
                getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        netCallback = null
    }

    /** "Disconnect" while paused. */
    private fun endPause() {
        clearPause()
        CoreState.set("stopped")
        removeForeground()
        stopSelf()
    }

    /** Network changes (new Wi-Fi, mobile data) are the moment to recheck. */
    private fun watchNetwork() {
        if (netCallback != null || Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = recheckSoon()
            override fun onLost(network: Network) = recheckSoon()
        }
        try {
            getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(cb)
            netCallback = cb
        } catch (e: Exception) {
            Log.w(TAG, "network callback: $e")
        }
    }

    private fun recheckSoon() {
        main.post {
            if (!paused || pausedUntil != 0L) return@post
            main.removeCallbacks(routerTask)
            main.postDelayed(routerTask, 3_000L)
        }
    }

    private fun probeRouter(host: String): Boolean = try {
        val c = URL("http", host, 80, "/cgi-bin/vpnhub?op=hello").openConnection() as HttpURLConnection
        c.connectTimeout = 1500
        c.readTimeout = 1500
        try {
            c.responseCode == 200 && c.inputStream.bufferedReader().readText().contains("vpnhub_router")
        } finally {
            c.disconnect()
        }
    } catch (_: Exception) {
        false
    }

    private fun startVpn() {
        try {
            val cfgFile = configFile(this)
            if (!cfgFile.exists()) throw IllegalStateException(T("沒有設定檔，請先匯入訂閱"))
            val port = mixedPort(cfgFile.readText())

            val proc = launchCore()

            if (!waitPort(port, proc, 30_000)) {
                val tail = synchronized(logTail) { logTail.takeLast(3).joinToString("\n") }
                throw IllegalStateException(T("核心啟動失敗") + "\n$tail")
            }
            if (stopping) return

            val builder = Builder()
                .setSession("VPN-HUB")
                .setMtu(8500)
                .addAddress("172.19.0.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("172.19.0.2")
                .addDisallowedApplication(packageName)
            try {
                builder.addAddress("fdfe:dcba:9876::1", 126).addRoute("::", 0)
            } catch (e: Exception) {
                Log.w(TAG, "IPv6 disabled: $e")
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) builder.setMetered(false)
            builder.setConfigureIntent(openAppIntent())

            val fd = builder.establish() ?: throw IllegalStateException(T("VPN 權限被拒絕"))
            if (stopping) {
                fd.close()
                return
            }
            tun = fd

            val hevCfg = File(coreDir(this), "tunnel.yml")
            hevCfg.writeText(
                """
                tunnel:
                  mtu: 8500
                  ipv4: 172.19.0.1
                  ipv6: 'fdfe:dcba:9876::1'
                socks5:
                  port: $port
                  address: 127.0.0.1
                  udp: 'udp'
                misc:
                  task-stack-size: 86016
                  log-level: warn
                """.trimIndent()
            )
            if (!TProxyService.TProxyStartService(hevCfg.path, fd.fd)) {
                throw IllegalStateException(T("tun2socks 啟動失敗"))
            }
            tunnelStarted = true
            CoreState.set("connected")
        } catch (e: Throwable) {
            Log.e(TAG, "start failed", e)
            stopVpn(e.message ?: e.toString())
        }
    }

    /**
     * Fixes the saved profile as the app does when it downloads one
     * (profile_fix.dart): IPv4-only DNS (an IPv6 address the server cannot
     * reach made connections close at once) and no QUIC (UDP 443) through the
     * proxy. Done here too for a profile saved by an older version, which the
     * system can start by itself (always-on VPN, resuming a pause).
     */
    private fun fixProfile(file: File) {
        try {
            val cfg = JSONObject(file.readText())
            var changed = false
            val dns = cfg.optJSONObject("dns")
            if (dns != null && !dns.has("strategy")) {
                dns.put("strategy", "ipv4_only")
                changed = true
            }
            val route = cfg.optJSONObject("route")
            if (route != null) {
                val rules = route.optJSONArray("rules") ?: org.json.JSONArray().also { route.put("rules", it) }
                var has = false
                for (i in 0 until rules.length()) {
                    val r = rules.optJSONObject(i) ?: continue
                    val t = r.toString()
                    if (r.optString("action") == "reject" && t.contains("443") && t.contains("udp")) has = true
                }
                if (!has) {
                    rules.put(
                        JSONObject()
                            .put("network", org.json.JSONArray().put("udp"))
                            .put("port", org.json.JSONArray().put(443))
                            .put("action", "reject")
                    )
                    changed = true
                }
            }
            if (changed) file.writeText(cfg.toString(2))
        } catch (e: Exception) {
            Log.w(TAG, "fix profile: $e")
        }
    }

    /** Starts the sing-box process; [core] is set to it. */
    private fun launchCore(): Process {
        val bin = File(applicationInfo.nativeLibraryDir, "libsingbox.so")
        if (!bin.exists()) throw IllegalStateException(T("此 APK 不支援本機 CPU 架構（{}）", Build.SUPPORTED_ABIS.firstOrNull()))
        fixProfile(configFile(this))
        val proc = ProcessBuilder(bin.path, "run", "-c", configFile(this).path, "-D", coreDir(this).path)
            .redirectErrorStream(true)
            .start()
        core = proc
        thread(name = "vpnhub-core-log") { pumpLog(proc) }
        thread(name = "vpnhub-core-wait") {
            val code = proc.waitFor()
            // A replaced core (reload) exits on purpose: only the current one counts.
            if (!stopping && core === proc) onCoreDied(code)
        }
        return proc
    }

    /**
     * The core exited by itself. Android kills child processes of apps in
     * some situations (low memory, the "phantom process" limit of Android
     * 12+), so restart it rather than drop the VPN; give up only if it keeps
     * dying.
     */
    private fun onCoreDied(code: Int) {
        val now = System.currentTimeMillis()
        val tail = synchronized(logTail) { logTail.takeLast(3).joinToString("\n") }
        val recent = synchronized(coreDeaths) {
            coreDeaths.addLast(now)
            while (coreDeaths.isNotEmpty() && now - coreDeaths.first() > 5 * 60_000L) coreDeaths.removeFirst()
            coreDeaths.size
        }
        if (recent > 5) {
            stopVpn(T("核心已退出（{}）", code) + "\n$tail")
            return
        }
        Log.w(TAG, "core exited ($code), restarting: $tail")
        restartCore("restart")
    }

    /** Replaces the running core (new profile or after a crash); the TUN and tun2socks stay up. */
    @Synchronized
    private fun restartCore(why: String) {
        if (stopping || paused || tun == null) return
        try {
            val port = mixedPort(configFile(this).readText())
            val old = core
            core = null
            old?.destroy()
            old?.waitFor()
            val proc = launchCore()
            if (!waitPort(port, proc, 30_000)) {
                val tail = synchronized(logTail) { logTail.takeLast(3).joinToString("\n") }
                throw IllegalStateException(T("核心啟動失敗") + "\n$tail")
            }
            Log.i(TAG, "core $why done")
            CoreState.set("connected")
        } catch (e: Throwable) {
            Log.e(TAG, "core $why failed", e)
            stopVpn(e.message ?: e.toString())
        }
    }

    /** Stops the tunnel and the core, keeping the service. */
    @Synchronized
    private fun teardown() {
        stopping = true
        if (tunnelStarted) {
            try {
                TProxyService.TProxyStopService()
            } catch (_: Throwable) {
            }
            tunnelStarted = false
        }
        try {
            tun?.close()
        } catch (_: Exception) {
        }
        tun = null
        core?.destroy()
        core = null
    }

    private fun removeForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    @Synchronized
    private fun stopVpn(error: String?) {
        if (paused) return
        if (stopping && core == null && tun == null) return
        stopping = true
        if (error == null) CoreState.set("stopping")
        if (tunnelStarted) {
            try {
                TProxyService.TProxyStopService()
            } catch (_: Throwable) {
            }
            tunnelStarted = false
        }
        try {
            tun?.close()
        } catch (_: Exception) {
        }
        tun = null
        core?.destroy()
        core = null
        CoreState.set(if (error != null) "error:$error" else "stopped")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun pumpLog(proc: Process) {
        val log = File(coreDir(this), "core.log")
        try {
            log.bufferedWriter().use { w ->
                proc.inputStream.bufferedReader().forEachLine { line ->
                    w.write(line)
                    w.newLine()
                    w.flush()
                    synchronized(logTail) {
                        logTail.addLast(line)
                        while (logTail.size > 50) logTail.removeFirst()
                    }
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun waitPort(port: Int, proc: Process, timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline && !stopping) {
            if (!proc.isAliveCompat()) return false
            try {
                Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 300) }
                return true
            } catch (_: Exception) {
                Thread.sleep(200)
            }
        }
        return false
    }

    private fun Process.isAliveCompat(): Boolean = try {
        exitValue()
        false
    } catch (_: IllegalThreadStateException) {
        true
    }

    private fun mixedPort(config: String): Int {
        val inbounds = JSONObject(config).optJSONArray("inbounds") ?: return 2080
        for (i in 0 until inbounds.length()) {
            val ib = inbounds.getJSONObject(i)
            if (ib.optString("type") == "mixed" || ib.optString("type") == "socks") {
                return ib.optInt("listen_port", 2080)
            }
        }
        return 2080
    }

    private fun openAppIntent(): PendingIntent = PendingIntent.getActivity(
        this, 0, Intent(this, MainActivity::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun notifyPaused() {
        val resume = PendingIntent.getService(
            this, 2, Intent(this, HubVpnService::class.java).setAction(ACTION_RESUME),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, HubVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val text = if (pausedUntil > 0) {
            T("{} 自動恢復", SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(pausedUntil)))
        } else {
            T("在 VPN-HUB 路由器的網絡，整個網絡已經翻牆。離開後自動恢復")
        }
        val n = notificationBuilder()
            .setSmallIcon(R.drawable.ic_vpn)
            .setContentTitle(if (pausedUntil > 0) T("VPN 已暫停") else T("由路由器保護"))
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setOngoing(true)
            .setContentIntent(openAppIntent())
            .addAction(Notification.Action.Builder(null, T("立即恢復"), resume).build())
            .addAction(Notification.Action.Builder(null, T("斷開"), stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFY_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFY_ID, n)
        }
    }

    private fun notificationBuilder(): Notification.Builder {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, T("VPN 連接"), NotificationManager.IMPORTANCE_LOW))
            return Notification.Builder(this, CHANNEL)
        }
        @Suppress("DEPRECATION")
        return Notification.Builder(this)
    }

    private fun startForegroundCompat() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, T("VPN 連接"), NotificationManager.IMPORTANCE_LOW))
        }
        val stop = PendingIntent.getService(
            this, 1, Intent(this, HubVpnService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val n = builder
            .setSmallIcon(R.drawable.ic_vpn)
            .setContentTitle("VPN-HUB")
            .setContentText(T("已連接"))
            .setOngoing(true)
            .setContentIntent(openAppIntent())
            .addAction(Notification.Action.Builder(null, T("斷開"), stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFY_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFY_ID, n)
        }
    }
}
