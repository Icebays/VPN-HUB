package com.vpnhub.vpnhub

import android.content.Context

// The texts here are Traditional Chinese ones in T("…"), as in the app (see
// lib/i18n.dart); i18n/i18n.py writes the others to Strings.kt.

/** The language in use. The app says which; it is kept for the VPN service. */
object Language {
    private var index = 0

    fun load(context: Context) = use(prefs(context).getString("lang", null))

    fun set(context: Context, code: String) {
        prefs(context).edit().putString("lang", code).apply()
        use(code)
    }

    fun find(key: String): String = if (index == 0) key else stringTable[key]?.get(index - 1) ?: key

    private fun use(code: String?) {
        index = listOf("zh-Hant", "zh-Hans", "yue", "en").indexOf(code).coerceAtLeast(0)
    }

    private fun prefs(context: Context) = context.getSharedPreferences("vpnhub_native", Context.MODE_PRIVATE)
}

/** [key] in the language in use, with [args] in the places of its {}. */
@Suppress("FunctionName")
fun T(key: String, vararg args: Any?): String {
    var next = 0
    return Regex("\\{(\\d*)\\}").replace(Language.find(key)) { m ->
        val i = m.groupValues[1].toIntOrNull() ?: next++
        args.getOrNull(i)?.toString() ?: ""
    }
}
