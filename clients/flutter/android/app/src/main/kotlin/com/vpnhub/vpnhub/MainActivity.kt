package com.vpnhub.vpnhub

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_VPN = 7001
        private const val REQ_NOTIFY = 7002
    }

    private var pending: MethodChannel.Result? = null
    private var nfc: NfcChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        Language.load(this)
        nfc = NfcChannel(this, messenger)

        MethodChannel(messenger, "vpnhub/core").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val config = call.argument<String>("config")
                    if (config == null) {
                        result.error("bad_args", "missing config", null)
                        return@setMethodCallHandler
                    }
                    HubVpnService.configFile(this).writeText(config)
                    requestNotifications()
                    val prepare = VpnService.prepare(this)
                    if (prepare != null) {
                        pending?.error("cancelled", "superseded", null)
                        pending = result
                        startActivityForResult(prepare, REQ_VPN)
                    } else {
                        startVpnService()
                        result.success(null)
                    }
                }
                "pause" -> {
                    val until = call.argument<Number>("until")?.toLong() ?: 0L
                    val hosts = call.argument<List<String>>("hosts") ?: emptyList()
                    startService(
                        Intent(this, HubVpnService::class.java)
                            .setAction(HubVpnService.ACTION_PAUSE)
                            .putExtra("until", until)
                            .putExtra("hosts", hosts.toTypedArray()),
                    )
                    result.success(null)
                }
                "stop" -> {
                    startService(Intent(this, HubVpnService::class.java).setAction(HubVpnService.ACTION_STOP))
                    result.success(null)
                }
                "status" -> result.success(CoreState.status)
                "install" -> {
                    val uri = FileProvider.getUriForFile(this, "$packageName.update", File(call.argument<String>("path") ?: ""))
                    // The system asks, first for leave to install apps
                    // from here if it has not been given.
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                    )
                    result.success(null)
                }
                "language" -> {
                    Language.set(this, call.argument<String>("code") ?: "")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "vpnhub/core/status").setStreamHandler(object : EventChannel.StreamHandler {
            private var listener: ((String) -> Unit)? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                val l: (String) -> Unit = { events.success(it) }
                listener = l
                CoreState.listen(l)
            }

            override fun onCancel(arguments: Any?) {
                listener?.let { CoreState.unlisten(it) }
                listener = null
            }
        })
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_VPN) {
            val r = pending
            pending = null
            if (resultCode == RESULT_OK) {
                startVpnService()
                r?.success(null)
            } else {
                CoreState.set("stopped")
                r?.error("denied", T("需要允許 VPN 權限才能連接"), null)
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        nfc?.stopShare()
        nfc?.stopReader()
        super.onDestroy()
    }

    private fun startVpnService() {
        val i = Intent(this, HubVpnService::class.java).setAction(HubVpnService.ACTION_START)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
    }

    private fun requestNotifications() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFY)
        }
    }
}
