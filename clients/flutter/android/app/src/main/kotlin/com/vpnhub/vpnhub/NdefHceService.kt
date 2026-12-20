package com.vpnhub.vpnhub

import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.cardemulation.HostApduService
import android.os.Bundle

/**
 * The admin's phone as an NFC tag: while the admin is sending a
 * subscription, this answers like an NFC Forum Type 4 tag holding one
 * URI record (the vpnhub://import link). Other phones read it as an
 * ordinary NDEF tag: Android in the app's reader or its own tag
 * dispatch, iPhone with Core NFC.
 */
class NdefHceService : HostApduService() {
    companion object {
        /** The NDEF message on offer; null when not sending. */
        @Volatile
        var message: ByteArray? = null

        /** Called once a phone has read the whole message. */
        @Volatile
        var onRead: (() -> Unit)? = null

        fun offer(link: String?) {
            message = link?.let { NdefMessage(NdefRecord.createUri(it)).toByteArray() }
        }

        private val AID = hex("D2760000850101")
        private val CC_ID = hex("E103")
        private val NDEF_ID = hex("E104")
        private val OK = hex("9000")
        private val NOT_FOUND = hex("6A82")
        private val BAD = hex("6D00")
        private val WRONG_P = hex("6B00")

        private fun hex(s: String) = ByteArray(s.length / 2) { s.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    }

    private enum class File { NONE, CC, NDEF }

    private var selected = File.NONE
    private var appSelected = false

    private fun ndefFile(): ByteArray? {
        val m = message ?: return null
        return byteArrayOf((m.size shr 8).toByte(), m.size.toByte()) + m
    }

    private fun ccFile(size: Int): ByteArray = byteArrayOf(
        0x00, 0x0F, // CC length
        0x20, // mapping version 2.0
        0x00, 0x3B, // MLe: most bytes per READ BINARY
        0x00, 0x34, // MLc
        0x04, 0x06, // NDEF file control TLV
        0xE1.toByte(), 0x04, // file id
        (size shr 8).toByte(), size.toByte(), // largest NDEF file
        0x00, // read: open
        0xFF.toByte(), // write: none
    )

    override fun processCommandApdu(apdu: ByteArray, extras: Bundle?): ByteArray {
        if (apdu.size < 4) return BAD
        val ins = apdu[1].toInt() and 0xFF
        val p1 = apdu[2].toInt() and 0xFF
        val p2 = apdu[3].toInt() and 0xFF
        return when (ins) {
            0xA4 -> select(apdu, p1)
            0xB0 -> read(apdu, (p1 shl 8) or p2)
            else -> BAD
        }
    }

    private fun select(apdu: ByteArray, p1: Int): ByteArray {
        if (apdu.size < 5) return BAD
        val lc = apdu[4].toInt() and 0xFF
        if (apdu.size < 5 + lc) return BAD
        val data = apdu.copyOfRange(5, 5 + lc)
        if (p1 == 0x04) { // by name: the NDEF application
            appSelected = data.contentEquals(AID) && message != null
            selected = File.NONE
            return if (appSelected) OK else NOT_FOUND
        }
        if (!appSelected) return NOT_FOUND
        selected = when {
            data.contentEquals(CC_ID) -> File.CC
            data.contentEquals(NDEF_ID) -> File.NDEF
            else -> return NOT_FOUND
        }
        return OK
    }

    private fun read(apdu: ByteArray, offset: Int): ByteArray {
        val ndef = ndefFile() ?: return NOT_FOUND
        val file = when (selected) {
            File.CC -> ccFile(maxOf(ndef.size, 0x0400))
            File.NDEF -> ndef
            File.NONE -> return NOT_FOUND
        }
        if (offset > file.size) return WRONG_P
        var le = if (apdu.size > 4) apdu[apdu.size - 1].toInt() and 0xFF else 0
        if (le == 0) le = 256
        val end = minOf(file.size, offset + le)
        // The reader asks for the length (2 bytes) first, then the rest.
        if (selected == File.NDEF && end == file.size && end > 2) onRead?.invoke()
        return file.copyOfRange(offset, end) + OK
    }

    override fun onDeactivated(reason: Int) {
        appSelected = false
        selected = File.NONE
    }
}
