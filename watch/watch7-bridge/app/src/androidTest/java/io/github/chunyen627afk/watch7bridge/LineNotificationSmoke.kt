package io.github.chunyen627afk.watch7bridge

import android.app.Instrumentation
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import io.github.chunyen627afk.watch7bridge.ancs.Ancs
import io.github.chunyen627afk.watch7bridge.ancs.AncsAttributes
import io.github.chunyen627afk.watch7bridge.ancs.AncsEvent
import java.util.UUID

/** Only the instrumentation APK can inject these synthetic notifications. */
fun Instrumentation.checkLineNotifications() {
    val ctx = targetContext
    ctx.startForegroundService(Intent(ctx, BridgeService::class.java))
    fun awaitCondition(description: String, test: () -> Boolean) {
        val until = SystemClock.elapsedRealtime() + 6000
        while (!test()) {
            check(SystemClock.elapsedRealtime() < until) { description }
            SystemClock.sleep(100)
        }
    }
    awaitCondition("Bridge service did not start") { BridgeService.instance != null }
    val service = checkNotNull(BridgeService.instance)
    val nm = ctx.getSystemService(NotificationManager::class.java)
    val uid = generateSequence { UUID.randomUUID().leastSignificantBits.toInt() }
        .first { id -> nm.activeNotifications.none { it.id == id } }.toLong() and 0xffffffffL
    val activity = startActivitySync(Intent(ctx, LineMessagesActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    fun containsText(view: View, value: String): Boolean = when (view) {
        is TextView -> view.text.contains(value)
        is ViewGroup -> (0 until view.childCount).any { containsText(view.getChildAt(it), value) }
        else -> false
    }
    fun inPage(value: String): Boolean {
        var found = false
        runOnMainSync { found = containsText(activity.window.decorView, value) }
        return found
    }
    try {
        fun sample(event: Int, title: String, subtitle: String, message: String, expected: String) {
            runOnMainSync {
                service.onNotification(AncsEvent(event, 0, 4, 1, uid), AncsAttributes(uid,
                    mapOf(Ancs.ATTR_APP_ID to "jp.naver.line", Ancs.ATTR_TITLE to title,
                        Ancs.ATTR_SUBTITLE to subtitle, Ancs.ATTR_MESSAGE to message)))
            }
            awaitCondition("Posted notification missing expected synthetic sender or body") {
                val posted = nm.activeNotifications.firstOrNull { it.id == uid.toInt() && it.tag == "ancs" }?.notification
                    ?: return@awaitCondition false
                if (posted.contentIntent == null) return@awaitCondition false
                val channel = nm.getNotificationChannel(posted.channelId)
                if (event == Ancs.EVENT_ADDED && (channel.importance != NotificationManager.IMPORTANCE_HIGH ||
                    !channel.shouldVibrate())) return@awaitCondition false
                if (event == Ancs.EVENT_MODIFIED && channel.importance != NotificationManager.IMPORTANCE_LOW) return@awaitCondition false
                val extras = posted.extras
                extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() == expected &&
                    extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() == message
            }
            awaitCondition("LINE page missing expected synthetic sender or body") { inPage(expected) && inPage(message) }
        }
        val filteredUid = uid xor 0x80000000L
        if (AppRules(ctx).importantOnly) {
            runOnMainSync {
                service.onNotification(AncsEvent(Ancs.EVENT_ADDED, 0, 0, 1, filteredUid),
                    AncsAttributes(filteredUid, mapOf(Ancs.ATTR_APP_ID to "example.promotion")))
            }
        }
        sample(Ancs.EVENT_ADDED, "測試小林", "", "測試訊息：我到了", "測試小林")
        if (AppRules(ctx).importantOnly) {
            check(nm.activeNotifications.none { it.tag == "ancs" && it.id == filteredUid.toInt() })
        }
        sample(Ancs.EVENT_MODIFIED, "未知", "測試群組", "測試小李：明天見", "測試群組")
        runOnMainSync { service.onNotificationRemoved(uid) }
        awaitCondition("Cleared synthetic message still visible") { !inPage("測試小李：明天見") }
    } finally {
        runOnMainSync { service.onNotificationRemoved(uid); activity.finish() }
    }
}
