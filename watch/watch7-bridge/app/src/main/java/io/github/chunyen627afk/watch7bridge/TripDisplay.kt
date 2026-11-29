package io.github.chunyen627afk.watch7bridge

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import org.json.JSONObject

/**
 * 保存 iPhone 傳來的導航內容，並在導航開始時打開獨立的導航頁（[NavActivity]）。
 * 導航頁在前景時螢幕恆亮；離開後可從「手錶導航」圖示、通知或語音導航選單叫回來。
 */
internal class TripDisplay(private val context: Context) {
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { clear() }
    private var tripId: String? = null

    var heading = ""
        private set
    var text = ""
        private set
    var path = IntArray(0)
        private set
    var turn = IntArray(0)
        private set

    /** 導航頁在前景時登記；內容變動或導航結束時呼叫。 */
    var page: (() -> Unit)? = null

    val active: Boolean get() = tripId != null

    fun showCurrent() {
        if (tripId == null) return
        open()
    }

    fun receive(msg: JSONObject) {
        val id = msg.optString("trip")
        if (id.isBlank()) return
        val state = msg.optString("state")
        if (state == "ended") {
            if (tripId == id) clear()
            return
        }
        if (state !in setOf("routing", "guiding", "rerouting")) return
        val fresh = tripId != id
        if (fresh) { clear(); tripId = id }
        handler.removeCallbacks(timeout)
        handler.postDelayed(timeout, 35_000)
        val meters = msg.optInt("meters", -1)
        val newHeading = listOf(msg.optString("arrow"), if (meters >= 0 && state == "guiding") "$meters 公尺" else "")
            .filter { it.isNotBlank() }.joinToString("  ")
        val newText = msg.optString("text")
        if (fresh || newHeading != heading || newText != text) {
            heading = newHeading
            text = newText
            val open = PendingIntent.getActivity(
                context, 3, pageIntent(), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val note = NotificationCompat.Builder(context, "nav")
                .setSmallIcon(R.drawable.ic_link).setOngoing(true).setOnlyAlertOnce(true)
                .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
                .setContentTitle(heading.ifEmpty { "導航" }).setContentText(text).setContentIntent(open)
            notifications.notify("phone-trip", 4, note.build())
        }
        path = ints(msg.optJSONArray("path"))
        turn = ints(msg.optJSONArray("turn"))
        // 新的導航自動打開導航頁；之後使用者自己離開就不再搶畫面
        if (fresh) open()
        val shown = page
        if (shown != null) {
            wake()
            shown()
        }
    }

    private fun ints(array: org.json.JSONArray?): IntArray =
        if (array == null) IntArray(0) else IntArray(array.length()) { array.optInt(it) }

    private fun pageIntent() = Intent(context, NavActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    private fun open() {
        try { context.startActivity(pageIntent()) } catch (_: RuntimeException) { }
    }

    /** 導航頁開著但螢幕被關掉（例如手掌蓋住）時，有新內容就把它點亮。 */
    @Suppress("DEPRECATION")
    private fun wake() {
        if (power.isInteractive) return
        try {
            power.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "watch7bridge:nav",
            ).acquire(3000)
        } catch (_: SecurityException) { }
    }

    fun clear() {
        handler.removeCallbacks(timeout)
        notifications.cancel("phone-trip", 4)
        tripId = null
        heading = ""
        text = ""
        path = IntArray(0)
        turn = IntArray(0)
        page?.invoke()
    }
}
