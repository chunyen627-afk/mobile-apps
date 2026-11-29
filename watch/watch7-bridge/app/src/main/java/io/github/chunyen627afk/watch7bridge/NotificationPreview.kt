package io.github.chunyen627afk.watch7bridge

/** Keep the phone's text intact, including group labels and hidden-message notices. */
internal data class NotificationPreview(val heading: String, val body: String) {
    companion object {
        fun from(app: String, title: String, subtitle: String, message: String, call: Boolean): NotificationPreview {
            val top = title.trim()
            val sub = subtitle.trim()
            val unnamed = top.isEmpty() || top in setOf("未知", "不明", "未知來電者") ||
                top.equals("unknown", ignoreCase = true) || top.equals("unknown caller", ignoreCase = true)
            val generic = unnamed || top.equals(app, ignoreCase = true)
            val useSubtitle = generic && sub.isNotEmpty() && !sub.equals(top, ignoreCase = true)
            val heading = when {
                useSubtitle -> sub
                unnamed && call -> "$app 來電（手機未提供名稱）"
                unnamed -> app
                else -> top
            }
            val body = listOf(if (useSubtitle) "" else sub, message)
                .filter { it.isNotBlank() }.distinct().joinToString("\n")
            return NotificationPreview(heading, body)
        }
    }
}
