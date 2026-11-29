package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import org.json.JSONObject

/**
 * 同名地點有好幾個時（不同院區、分店），iPhone 送來候選清單，在這裡點一個才開始導航。
 * 由近到遠排列；沒選就不會出發。
 */
class ChoiceActivity : Activity() {

    private val handler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        show(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        show(intent)
    }

    private fun show(intent: Intent) {
        handler.removeCallbacksAndMessages(null)
        val places = PlaceList.parse(intent.getStringExtra(EXTRA_JSON) ?: "")
        if (places.isEmpty()) { finish(); return }
        val density = resources.displayMetrics.density
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            // 圓形螢幕：上下留白，第一個與最後一個選項捲到中間時才不會被切到
            setPadding((30 * density).toInt(), (34 * density).toInt(), (30 * density).toInt(), (60 * density).toInt())
        }
        column.addView(TextView(this).apply {
            text = "要去哪一個？"
            textSize = 16f
            gravity = Gravity.CENTER
            setTextColor(android.graphics.Color.WHITE)
            setPadding(0, 0, 0, (6 * density).toInt())
        })
        places.forEachIndexed { index, place ->
            // 名稱與地址各一列；太長就用跑馬燈捲動，不截斷
            fun line(content: String, size: Float, color: Int) = TextView(this).apply {
                text = content
                textSize = size
                setTextColor(color)
                gravity = Gravity.CENTER
                isSingleLine = true
                ellipsize = TextUtils.TruncateAt.MARQUEE
                marqueeRepeatLimit = -1
                setHorizontallyScrolling(true)
                isSelected = true
            }
            val item = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                background = android.graphics.drawable.GradientDrawable().apply {
                    setColor(android.graphics.Color.rgb(51, 49, 63))
                    cornerRadius = 26 * density
                }
                val h = (14 * density).toInt()
                val v = (9 * density).toInt()
                setPadding(h, v, h, v)
                isClickable = true
                setOnClickListener { choose(index) }
                addView(line(place.name, 17f, android.graphics.Color.WHITE))
                val sub = PlaceList.subtitle(place)
                if (sub.isNotEmpty()) addView(line(sub, 14f, android.graphics.Color.rgb(190, 200, 215)))
            }
            column.addView(item, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = (5 * density).toInt() })
        }
        column.addView(Button(this).apply {
            text = "取消"
            textSize = 15f
            gravity = Gravity.CENTER
            setOnClickListener {
                BridgeService.instance?.link?.sendToPhone("{\"t\":\"navigate_stop\"}")
                finish()
            }
        }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        setContentView(ScrollView(this).apply { addView(column) })
        // iPhone 那邊 90 秒沒收到選擇就取消，這一頁也跟著關
        handler.postDelayed({ finish() }, 90_000)
    }

    private fun choose(index: Int) {
        val sent = BridgeService.instance?.link?.sendToPhone("{\"t\":\"choose\",\"i\":$index}") == true
        if (!sent) Toast.makeText(this, "尚未連上 iPhone 的工具箱", Toast.LENGTH_LONG).show()
        finish()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        private const val EXTRA_JSON = "choices"

        fun open(context: Context, json: String) {
            val intent = Intent(context, ChoiceActivity::class.java)
                .putExtra(EXTRA_JSON, json)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            try { context.startActivity(intent) } catch (_: RuntimeException) { }
        }
    }
}

/** iPhone 送來的候選地點。純文字處理，可在電腦上測試。 */
object PlaceList {
    data class Place(val name: String, val detail: String, val meters: Int)

    fun parse(json: String): List<Place> = try {
        val items = JSONObject(json).optJSONArray("items")
        if (items == null) emptyList() else (0 until items.length()).mapNotNull { i ->
            val o = items.optJSONObject(i) ?: return@mapNotNull null
            val name = o.optString("n").trim()
            if (name.isEmpty()) null else Place(name, o.optString("d").trim(), o.optInt("m", -1))
        }
    } catch (_: org.json.JSONException) {
        emptyList()
    }

    fun distance(meters: Int): String = when {
        meters < 0 -> ""
        meters < 1000 -> "$meters 公尺"
        meters < 100_000 -> "${meters / 1000}.${meters % 1000 / 100} 公里"
        else -> "${meters / 1000} 公里"
    }

    /** 距離在前（最好認），後面是完整地址（去掉郵遞區號與「台灣」）；太長由畫面用跑馬燈捲動。 */
    fun subtitle(place: Place): String {
        val address = place.detail.trimStart { it.isDigit() || it == ' ' }.removePrefix("台灣").removePrefix("臺灣").trim()
        return listOf(distance(place.meters), address).filter { it.isNotEmpty() }.joinToString(" · ")
    }
}
