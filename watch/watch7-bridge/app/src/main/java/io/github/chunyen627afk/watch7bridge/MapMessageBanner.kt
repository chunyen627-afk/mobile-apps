package io.github.chunyen627afk.watch7bridge

import android.app.KeyguardManager
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView
import kotlin.math.roundToInt

/** A noninteractive caption over Maps. The ordinary notification remains in the tray. */
internal class MapMessageBanner(private val context: Context) {
    private val power = context.getSystemService(PowerManager::class.java)
    private val lock = context.getSystemService(KeyguardManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private val close = Runnable { hide() }
    private val checkMap = object : Runnable {
        override fun run() {
            if (mapsVisible()) handler.postDelayed(this, 500) else hide()
        }
    }
    private var caption: TextView? = null
    private var uid: Long? = null

    fun mapsVisible(): Boolean {
        if (!power.isInteractive || lock.isDeviceLocked) return false
        return try {
            context.contentResolver.call(MAPS_URI, "isMapsVisible", null, null)?.getBoolean("visible") == true
        } catch (_: IllegalArgumentException) {
            false // An older or absent companion has no provider.
        } catch (_: SecurityException) {
            false
        }
    }

    fun show(messageId: Long, sender: String, body: String, seconds: Int = 3) {
        if (!Settings.canDrawOverlays(context) || !mapsVisible()) return
        val text = listOf(sender, body).filter { it.isNotBlank() }
            .joinToString(" · ") { it.replace('\n', ' ').take(160) }
        uid = messageId
        caption?.let { it.text = text; return } // A burst shares the first message's deadline.
        val windowContext = context.createDisplayContext(context.getSystemService(android.hardware.display.DisplayManager::class.java)
            .getDisplay(android.view.Display.DEFAULT_DISPLAY)).createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
        val view = TextView(windowContext).apply {
            this.text = text
            setTextColor(Color.WHITE)
            textSize = 14f
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            setPadding(dp(8), dp(3), dp(8), dp(3))
            background = GradientDrawable().apply { setColor(0xff202428.toInt()); cornerRadius = dp(10).toFloat() }
        }
        val params = WindowManager.LayoutParams((context.resources.displayMetrics.widthPixels * 0.70f).roundToInt(),
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_SECURE, PixelFormat.TRANSLUCENT).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = dp(29)
            title = "MapMessageBanner"
            alpha = 0.78f // Let touches pass through an untrusted overlay on Android 12+.
        }
        try {
            windowContext.getSystemService(WindowManager::class.java).addView(view, params)
        } catch (_: WindowManager.BadTokenException) {
            return
        } catch (_: SecurityException) {
            return
        }
        caption = view
        handler.postDelayed(close, seconds * 1000L)
        handler.postDelayed(checkMap, 500)
    }

    fun remove(messageId: Long) { if (uid == messageId) hide() }

    fun hide() {
        handler.removeCallbacks(checkMap)
        handler.removeCallbacks(close)
        caption?.let { it.context.getSystemService(WindowManager::class.java).removeViewImmediate(it) }
        caption = null
        uid = null
    }

    private fun dp(value: Int) = (context.resources.displayMetrics.density * value).roundToInt()

    private companion object {
        val MAPS_URI: Uri = Uri.parse("content://io.github.chunyen627afk.watchdisplay.maps")
    }
}
