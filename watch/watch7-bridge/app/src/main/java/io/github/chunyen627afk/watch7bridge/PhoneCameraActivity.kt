package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.graphics.BitmapFactory
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import android.view.Gravity
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import java.util.UUID

/** Watch controls are active only while this screen is visible. One JPEG is requested at a time. */
class PhoneCameraActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var preview: ImageView
    private lateinit var label: TextView
    private lateinit var button: Button
    private var session = ""
    private var opened = false
    private var lastFrame = 0L
    private var requestAt = 0L
    private var startAt = 0L
    private var shot: String? = null
    private var shotAt = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            val edge = (resources.displayMetrics.widthPixels * .13f).toInt()
            setPadding(edge, edge / 2, edge, edge / 2)
        }
        label = TextView(this).apply { gravity = Gravity.CENTER; textSize = 13f }
        preview = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER; contentDescription = "iPhone 取景" }
        button = Button(this).apply {
            text = "快門"
            setOnClickListener {
                if (!opened) { begin(); return@setOnClickListener }
                if (lastFrame == 0L || now() - lastFrame > 5000 || shot != null) return@setOnClickListener
                val id = UUID.randomUUID().toString()
                if (send("shutter", id)) {
                    shot = id
                    shotAt = now()
                    isEnabled = false
                    label.text = "等待儲存…"
                }
            }
        }
        col.addView(label)
        col.addView(preview, LinearLayout.LayoutParams(-1, 0, 1f))
        col.addView(button)
        setContentView(col)
    }

    override fun onResume() {
        super.onResume()
        current = this
        BridgeService.start(this)
        begin()
    }

    private fun begin() {
        if (opened) send("close")
        handler.removeCallbacks(poll)
        session = UUID.randomUUID().toString()
        opened = false
        startAt = now()
        requestAt = 0
        lastFrame = 0
        shot = null
        preview.setImageDrawable(null)
        button.text = "快門"
        button.isEnabled = false
        label.text = "連接 iPhone…"
        handler.post(poll)
    }

    private fun now() = SystemClock.elapsedRealtime()
    private fun send(op: String, capture: String? = null): Boolean {
        val data = JSONObject().put("t","camera").put("op",op).put("id",session)
        if (capture != null) data.put("shot",capture)
        return BridgeService.instance?.link?.sendToPhone(data.toString()) == true
    }

    private val poll = object : Runnable {
        override fun run() {
            val time = now()
            if ((!opened && time - startAt > 10000) ||
                (opened && time - maxOf(lastFrame, startAt) > 120000)) {
                if (opened) send("close")
                opened = false
                preview.setImageDrawable(null)
                label.text = "取景已逾時，請確認手機連線"
                button.text = "重新連線"
                button.isEnabled = true
                return
            }
            if (!opened) {
                opened = send("open")
                if (opened) label.text = "請點 iPhone 通知並解鎖"
            } else if (requestAt == 0L || time - requestAt > 4000) {
                if (send("frame")) requestAt = time
            }
            if (shot != null && time - shotAt > 12000) {
                shot = null
                label.text = "未收到儲存結果，請查看手機照片"
            }
            if (lastFrame > 0 && time - lastFrame > 5000) {
                preview.setImageDrawable(null)
                label.text = "等待新的取景畫面"
            }
            button.isEnabled = lastFrame > 0 && time - lastFrame < 5000 && shot == null
            handler.postDelayed(this, 750)
        }
    }

    private fun receive(data: JSONObject) {
        if (!opened || !session.equals(data.optString("id"), ignoreCase = true)) return
        requestAt = 0
        label.text = data.optString("status")
        val jpg = data.optString("jpeg")
        if (jpg.length in 1..22000) {
            val bytes = Base64.decode(jpg, Base64.DEFAULT)
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            if (bounds.outWidth in 1..220 && bounds.outHeight in 1..220) {
                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bmp != null) {
                    preview.setImageBitmap(bmp)
                    lastFrame = now()
                }
            }
        }
        if (shot?.equals(data.optString("shot"), ignoreCase = true) == true &&
            data.optString("result") in setOf("saved","failed")) shot = null
        button.isEnabled = lastFrame > 0 && now() - lastFrame < 5000 && shot == null
    }

    override fun onPause() {
        current = null
        handler.removeCallbacks(poll)
        if (opened) send("close")
        opened = false
        preview.setImageDrawable(null)
        super.onPause()
    }

    companion object {
        private var current: PhoneCameraActivity? = null
        val isVisible: Boolean get() = current != null
        fun deliver(data: JSONObject) { current?.receive(data) }
    }
}
