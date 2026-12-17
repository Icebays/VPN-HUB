package com.vpnhub.vpnhub

import android.os.Handler
import android.os.Looper

/**
 * Process-wide connection state shared between [HubVpnService] and the
 * Flutter event channel. Values match the Dart `CoreStatus` names; errors
 * are sent as `error:<message>`.
 */
object CoreState {
    private val main = Handler(Looper.getMainLooper())
    private val listeners = mutableSetOf<(String) -> Unit>()

    @Volatile
    var status: String = "stopped"
        private set

    fun set(value: String) {
        status = if (value.startsWith("error:")) "error" else value
        main.post { listeners.toList().forEach { it(value) } }
    }

    fun listen(l: (String) -> Unit) {
        main.post { listeners.add(l) }
    }

    fun unlisten(l: (String) -> Unit) {
        main.post { listeners.remove(l) }
    }
}
