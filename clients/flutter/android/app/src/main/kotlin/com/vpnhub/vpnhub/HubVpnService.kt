package com.vpnhub.vpnhub

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import org.json.JSONObject
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket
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
    private val logTail = ArrayDeque<String>()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn(null)
                return START_NOT_STICKY
            }
            else -> {
                startForegroundCompat()
                if (core == null) {
                    stopping = false
                    CoreState.set("connecting")
                    thread(name = "vpnhub-start") { startVpn() }
                }
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        stopVpn(null)
    }

    override fun onDestroy() {
        stopVpn(null)
        super.onDestroy()
    }

    private fun startVpn() {
        try {
            val cfgFile = configFile(this)
            if (!cfgFile.exists()) throw IllegalStateException("沒有設定檔，請先匯入訂閱")
            val port = mixedPort(cfgFile.readText())

            val bin = File(applicationInfo.nativeLibraryDir, "libsingbox.so")
            if (!bin.exists()) throw IllegalStateException("此 APK 不支援本機 CPU 架構 (${Build.SUPPORTED_ABIS.firstOrNull()})")

            val proc = ProcessBuilder(bin.path, "run", "-c", cfgFile.path, "-D", coreDir(this).path)
                .redirectErrorStream(true)
                .start()
            core = proc
            thread(name = "vpnhub-core-log") { pumpLog(proc) }
            thread(name = "vpnhub-core-wait") {
                val code = proc.waitFor()
                if (!stopping) {
                    val tail = synchronized(logTail) { logTail.takeLast(3).joinToString("\n") }
                    stopVpn("核心已退出 ($code)\n$tail")
                }
            }

            if (!waitPort(port, proc, 30_000)) {
                val tail = synchronized(logTail) { logTail.takeLast(3).joinToString("\n") }
                throw IllegalStateException("核心啟動失敗\n$tail")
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

            val fd = builder.establish() ?: throw IllegalStateException("VPN 權限被拒絕")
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
                throw IllegalStateException("tun2socks 啟動失敗")
            }
            tunnelStarted = true
            CoreState.set("connected")
        } catch (e: Throwable) {
            Log.e(TAG, "start failed", e)
            stopVpn(e.message ?: e.toString())
        }
    }

    @Synchronized
    private fun stopVpn(error: String?) {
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

    private fun startForegroundCompat() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "VPN 連接", NotificationManager.IMPORTANCE_LOW))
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
            .setContentText("已連接")
            .setOngoing(true)
            .setContentIntent(openAppIntent())
            .addAction(Notification.Action.Builder(null, "斷開", stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFY_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFY_ID, n)
        }
    }
}
