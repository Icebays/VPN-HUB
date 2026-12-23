package com.vpnhub.vpnhub

import android.app.Activity
import android.content.ComponentName
import android.content.pm.PackageManager
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.cardemulation.CardEmulation
import android.nfc.tech.Ndef
import android.nfc.tech.NdefFormatable
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * "vpnhub/nfc": send a subscription (the phone acts as a tag, see
 * [NdefHceService]), read one from another phone or a sticker, and write
 * a sticker.
 */
class NfcChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "vpnhub/nfc")
    private val adapter: NfcAdapter? get() = NfcAdapter.getDefaultAdapter(activity)
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "nfc" to (adapter != null),
                        "enabled" to (adapter?.isEnabled == true),
                        "hce" to activity.packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION),
                    ),
                )
                "share" -> {
                    NdefHceService.offer(call.argument<String>("link"))
                    NdefHceService.onRead = { main.post { channel.invokeMethod("shared", null) } }
                    prefer(true)
                    result.success(null)
                }
                "stopShare" -> {
                    stopShare()
                    result.success(null)
                }
                "read" -> startReader(result, null)
                "write" -> startReader(result, call.argument<String>("link"))
                "stop" -> {
                    stopReader()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun stopShare() {
        NdefHceService.offer(null)
        NdefHceService.onRead = null
        prefer(false)
    }

    // Answer as the tag before other apps that registered the same id.
    private fun prefer(on: Boolean) {
        val a = adapter ?: return
        try {
            val ce = CardEmulation.getInstance(a)
            if (on) ce.setPreferredService(activity, ComponentName(activity, NdefHceService::class.java))
            else ce.unsetPreferredService(activity)
        } catch (_: Exception) {
        }
    }

    /** Reads (or, with [write], writes) the next tag held to the phone. */
    private fun startReader(result: MethodChannel.Result, write: String?) {
        val a = adapter
        if (a == null) {
            result.error("unavailable", T("這部手機沒有 NFC"), null)
            return
        }
        if (!a.isEnabled) {
            result.error("disabled", T("請先在系統設定開啟 NFC"), null)
            return
        }
        pending?.error("cancelled", T("已取消"), null)
        pending = result
        // Not a tag ourselves while reading.
        NdefHceService.offer(null)
        val flags = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or
            NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V or NfcAdapter.FLAG_READER_NO_PLATFORM_SOUNDS
        a.enableReaderMode(activity, { tag -> onTag(tag, write) }, flags, null)
    }

    private fun onTag(tag: Tag, write: String?) {
        val out: Result<String> = runCatching { if (write == null) readTag(tag) else writeTag(tag, write) }
        main.post {
            val r = pending ?: return@post
            out.fold(
                onSuccess = {
                    pending = null
                    adapter?.disableReaderMode(activity)
                    r.success(it)
                },
                // A tag that is not ours, or moved away too soon: keep waiting.
                onFailure = { channel.invokeMethod("tagError", it.message) },
            )
        }
    }

    private fun readTag(tag: Tag): String {
        val ndef = Ndef.get(tag) ?: error(T("這不是 VPN-HUB 的 NFC"))
        ndef.connect()
        try {
            val msg = ndef.ndefMessage ?: error(T("NFC 沒有內容"))
            for (r in msg.records) {
                val uri = r.toUri()?.toString() ?: continue
                if (uri.startsWith("vpnhub://") || uri.contains("/s/")) return uri
            }
            error(T("這不是 VPN-HUB 的 NFC"))
        } finally {
            runCatching { ndef.close() }
        }
    }

    private fun writeTag(tag: Tag, link: String): String {
        val msg = NdefMessage(NdefRecord.createUri(link))
        val ndef = Ndef.get(tag)
        if (ndef != null) {
            ndef.connect()
            try {
                if (!ndef.isWritable) error(T("這張 NFC 貼紙已鎖定，不能寫入"))
                if (ndef.maxSize < msg.byteArrayLength) error(T("這張 NFC 貼紙容量太小（{} bytes）", ndef.maxSize))
                ndef.writeNdefMessage(msg)
            } finally {
                runCatching { ndef.close() }
            }
            return link
        }
        val f = NdefFormatable.get(tag) ?: error(T("這張 NFC 不支援寫入"))
        f.connect()
        try {
            f.format(msg)
        } finally {
            runCatching { f.close() }
        }
        return link
    }

    fun stopReader() {
        adapter?.disableReaderMode(activity)
        pending?.error("cancelled", T("已取消"), null)
        pending = null
    }
}
