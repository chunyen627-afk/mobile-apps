package io.github.chunyen627afk.watch7bridge

import android.content.Context
import org.json.JSONObject

/** Only overrides delivery for sources configured from the companion phone. */
internal class PhoneAlertSettings(context: Context) {
    private val prefs = context.getSharedPreferences("phone-alerts-v1", Context.MODE_PRIVATE)
    val seconds get() = prefs.getInt("seconds", 3)
    private val sources = setOf("line", "sms", "call")

    fun source(app: String, call: Boolean): String? = when {
        call -> "call"
        app == LineMessagesActivity.LINE_APP -> "line"
        app == "com.apple.MobileSMS" -> "sms"
        else -> null
    }

    fun options(source: String?): JSONObject? = source?.let { key ->
        prefs.getString(key, null)?.let { JSONObject(it) }
    }

    fun snapshot(): JSONObject = JSONObject().apply {
        put("seconds", seconds)
        for (source in sources) options(source)?.let { put(source, it) }
    }

    fun save(value: JSONObject): Boolean {
        if (value.optInt("seconds") !in setOf(0, 2, 3, 5)) return false
        val edit = prefs.edit().putInt("seconds", value.getInt("seconds"))
        for (source in sources) {
            if (!value.has(source)) { edit.remove(source); continue }
            val flags = value.optJSONObject(source) ?: return false
            if (listOf("enabled", "vibrate", "wake", "details").any { flags.opt(it) !is Boolean }) return false
            edit.putString(source, flags.toString())
        }
        return edit.commit()
    }
}
