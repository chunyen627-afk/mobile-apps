package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** Read only notifications posted by this bridge. Clearing a notification also removes it here. */
class LineMessagesActivity : Activity() {
    private lateinit var rows: LinearLayout
    private val changes = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = refresh()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val margin = (resources.displayMetrics.widthPixels * 0.13f).toInt()
        rows = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(margin, margin, margin, margin)
        }
        setContentView(ScrollView(this).apply { addView(rows) })
    }

    override fun onStart() {
        super.onStart()
        registerReceiver(changes, IntentFilter(CHANGED), Context.RECEIVER_NOT_EXPORTED)
        refresh()
    }

    override fun onStop() {
        unregisterReceiver(changes)
        super.onStop()
    }

    private fun refresh() {
        val messages = getSystemService(NotificationManager::class.java).activeNotifications
            .filter { it.tag == BridgeService.TAG_ANCS && it.notification.group == LINE_APP }
            .sortedByDescending { it.notification.`when` }
        rows.removeAllViews()
        label("LINE 訊息", 18f)
        if (messages.isEmpty()) {
            label("目前沒有 LINE 通知", 14f)
            return
        }
        val time = android.text.format.DateFormat.getTimeFormat(this)
        for (message in messages) {
            val n = message.notification
            val sender = n.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
            val text = n.extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: n.extras.getCharSequence(Notification.EXTRA_TEXT)
            val date = java.util.Date(n.`when`.takeIf { it > 0 } ?: message.postTime)
            label(time.format(date) + "　" + sender.ifBlank { "LINE" }, 14f)
            label(text?.takeIf { it.isNotBlank() } ?: "手機未提供訊息預覽", 16f)
        }
    }

    private fun label(value: CharSequence, size: Float) {
        rows.addView(TextView(this).apply {
            text = value
            textSize = size
            gravity = Gravity.CENTER
            setPadding(0, 5, 0, 5)
        })
    }

    companion object {
        const val LINE_APP = "jp.naver.line"
        const val CHANGED = "io.github.chunyen627afk.watch7bridge.LINE_NOTICES_CHANGED"
    }
}
