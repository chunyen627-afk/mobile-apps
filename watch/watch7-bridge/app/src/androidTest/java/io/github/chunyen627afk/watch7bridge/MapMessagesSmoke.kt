package io.github.chunyen627afk.watch7bridge

import android.app.Instrumentation
import android.app.NotificationManager
import android.content.Intent
import android.os.SystemClock
import android.view.inspector.WindowInspector
import io.github.chunyen627afk.watch7bridge.ancs.Ancs
import io.github.chunyen627afk.watch7bridge.ancs.AncsAttributes
import io.github.chunyen627afk.watch7bridge.ancs.AncsEvent
import java.util.UUID

/** Run with Maps already foreground. Uses two synthetic messages and removes only their UIDs. */
fun Instrumentation.checkMapMessages(): String {
    val ctx = targetContext
    ctx.startForegroundService(Intent(ctx, BridgeService::class.java))
    repeat(50) { if (BridgeService.instance == null) SystemClock.sleep(100) }
    val service = checkNotNull(BridgeService.instance)
    val nm = ctx.getSystemService(NotificationManager::class.java)
    val inspector = MapMessageBanner(ctx)
    check(inspector.mapsVisible()) { "Google Maps must be foreground and the watch unlocked" }
    val existing = nm.activeNotifications
    check(existing.count { it.tag == "ancs" } + 2 < BridgeService.MAX_MIRRORED_MESSAGES) { "Tray full; leave real messages in place" }
    val ids = generateSequence { UUID.randomUUID().leastSignificantBits and 0xffffffffL }
        .filter { candidate -> existing.none { it.id == candidate.toInt() } }.distinct().take(2).toList()
    fun send(index: Int, app: String) = runOnMainSync {
        val id = ids[index]
        service.onNotification(AncsEvent(Ancs.EVENT_ADDED, 0, 4, 1, id), AncsAttributes(id, mapOf(
            Ancs.ATTR_APP_ID to app, Ancs.ATTR_TITLE to "導航測試", Ancs.ATTR_MESSAGE to "模擬訊息 ${index + 1}")))
    }
    fun caption(): Boolean {
        var visible = false
        runOnMainSync { visible = WindowInspector.getGlobalWindowViews().any {
            (it.layoutParams as? android.view.WindowManager.LayoutParams)?.title == "MapMessageBanner"
        } }
        return visible
    }
    try {
        send(0, "jp.naver.line")
        val start = SystemClock.elapsedRealtime()
        check(caption()) { "LINE banner missing" }
        SystemClock.sleep(1300)
        send(1, "com.apple.MobileSMS")
        check(caption() && inspector.mapsVisible()) { "Second message covered Maps or banner missing" }
        var lastSeen = SystemClock.elapsedRealtime()
        while (caption()) {
            check(inspector.mapsVisible()) { "Foreground left Maps while displaying messages" }
            lastSeen = SystemClock.elapsedRealtime()
            check(lastSeen - start < 3800) { "Burst kept the banner open" }
            SystemClock.sleep(75)
        }
        val goneAt = SystemClock.elapsedRealtime() - start
        check(lastSeen - start >= 2650 && goneAt <= 3800) { "Unexpected duration: lastSeen=${lastSeen - start}, goneAt=$goneAt" }
        check(inspector.mapsVisible()) { "Maps did not remain foreground" }
        for (id in ids) check(nm.activeNotifications.any { it.id == id.toInt() && it.notification.channelId == "maps_messages" }) {
            "Missing retained quiet notification"
        }
        return "PASS: LINE + SMS; foreground stayed Maps; last visible ${lastSeen - start} ms, gone by $goneAt ms; both retained"
    } finally {
        runOnMainSync { ids.forEach(service::onNotificationRemoved) }
    }
}
