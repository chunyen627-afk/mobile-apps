package io.github.chunyen627afk.watch7bridge

import android.content.Context

/** 記住看過哪些 iPhone App，以及哪些被使用者關掉通知。 */
class AppRules(ctx: Context) {
    private val prefs = ctx.getSharedPreferences("app_rules", Context.MODE_PRIVATE)

    /** 看過的 App 識別碼，依顯示名稱排序。 */
    fun seen(): List<String> =
        prefs.getStringSet(KEY_SEEN, emptySet()).orEmpty()
            .sortedBy { BridgeService.appLabel(it).lowercase() }

    fun remember(appId: String) {
        if (appId.isBlank()) return
        val cur = prefs.getStringSet(KEY_SEEN, emptySet()).orEmpty()
        if (appId !in cur) prefs.edit().putStringSet(KEY_SEEN, cur + appId).apply()
    }

    fun isAllowed(appId: String): Boolean =
        appId !in prefs.getStringSet(KEY_BLOCKED, emptySet()).orEmpty()

    var importantOnly: Boolean
        get() = prefs.getBoolean("important_only", true)
        set(value) { prefs.edit().putBoolean("important_only", value).apply() }

    fun accepts(appId: String, call: Boolean): Boolean =
        isAllowed(appId) && (!importantOnly || isImportantSource(appId, call))

    fun isQuiet(appId: String): Boolean =
        appId in prefs.getStringSet("quiet", emptySet()).orEmpty()

    fun setQuiet(appId: String, quiet: Boolean) {
        val current = prefs.getStringSet("quiet", emptySet()).orEmpty()
        prefs.edit().putStringSet("quiet", if (quiet) current + appId else current - appId).apply()
    }

    fun setAllowed(appId: String, allowed: Boolean) {
        val cur = prefs.getStringSet(KEY_BLOCKED, emptySet()).orEmpty()
        val next = if (allowed) cur - appId else cur + appId
        prefs.edit().putStringSet(KEY_BLOCKED, next).apply()
    }

    private companion object {
        const val KEY_SEEN = "seen"
        const val KEY_BLOCKED = "blocked"
    }
}

internal fun isImportantSource(appId: String, call: Boolean): Boolean =
    call || appId == LineMessagesActivity.LINE_APP || appId == "com.apple.MobileSMS" ||
        appId == "com.apple.mobilephone" || appId == "com.apple.facetime"
