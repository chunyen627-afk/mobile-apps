package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * 獨立的導航頁：箭頭、距離、路名與前方路線。開著時螢幕恆亮。
 * 有自己的圖示與工作列項目，離開後可以再叫回來；導航結束時自動關閉。
 * 這一頁沒有按鈕，避免騎車時誤觸；要結束或換目的地，按兩下主畫面鍵。
 */
class NavActivity : Activity() {

    private lateinit var heading: TextView
    private lateinit var detail: TextView
    private lateinit var sketch: RouteSketchView
    private lateinit var speak: Button
    private var hadTrip = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        val density = resources.displayMetrics.density
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(0, (8 * density).toInt(), 0, 0)
            setBackgroundColor(Color.BLACK)
        }
        fun label(size: Float) = TextView(this).apply {
            textSize = size
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            root.addView(this)
        }
        // 圓形螢幕中間最寬：箭頭與距離在上，兩列指示文字放中間，路線圖放下面
        heading = label(34f)
        detail = label(18f).apply {
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams((196 * density).toInt(), LinearLayout.LayoutParams.WRAP_CONTENT)
        }
        sketch = RouteSketchView(this).apply {
            layoutParams = LinearLayout.LayoutParams((130 * density).toInt(), (92 * density).toInt())
            root.addView(this)
        }
        speak = Button(this).apply {
            text = "語音導航"
            setOnClickListener {
                startActivity(Intent(context, VoiceNavActivity::class.java))
                finish()
            }
            root.addView(this)
        }
        setContentView(root)
    }

    override fun onResume() {
        super.onResume()
        BridgeService.instance?.tripDisplay?.page = { runOnUiThread { render() } }
        render()
    }

    override fun onPause() {
        BridgeService.instance?.tripDisplay?.page = null
        super.onPause()
    }

    private fun render() {
        val trip = BridgeService.instance?.tripDisplay
        if (trip == null || !trip.active) {
            // 導航剛結束：關掉這一頁；本來就沒有導航：提示可以用語音開始
            if (hadTrip) { finish(); return }
            heading.text = "目前沒有導航"
            detail.text = ""
            sketch.visibility = View.GONE
            speak.visibility = View.VISIBLE
            return
        }
        hadTrip = true
        heading.text = trip.heading
        detail.text = trip.text
        sketch.visibility = if (trip.path.size >= 4) View.VISIBLE else View.GONE
        sketch.set(trip.path, trip.turn)
        speak.visibility = View.GONE
    }
}
