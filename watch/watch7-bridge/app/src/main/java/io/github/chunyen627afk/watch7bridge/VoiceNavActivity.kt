package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.io.File

/**
 * 語音導航：打開就開始錄音，說完自動停止，把錄音經藍牙交給 iPhone 辨識。
 * iPhone 把聽到的文字傳回來，在手錶上按「確定」才開始導航，聽錯就按「重講」。
 * 辨識、找地點、規劃路線都在 iPhone 上做，手錶不需要上網。
 * 有自己的圖示，可以指定給「按兩下主畫面鍵」。
 */
class VoiceNavActivity : Activity() {

    private val handler = Handler(Looper.getMainLooper())
    private var recorder: MediaRecorder? = null
    private lateinit var file: File
    private lateinit var label: TextView
    private lateinit var buttons: LinearLayout
    private lateinit var confirm: Button
    private lateinit var column: LinearLayout
    private var startedAt = 0L
    private var floor = 0
    private var spoke = false
    private var quietSince = 0L
    private var heard = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        label = TextView(this).apply {
            gravity = Gravity.CENTER
            textSize = 18f
            setTextColor(android.graphics.Color.WHITE)
            setOnClickListener { if (recorder != null) finishRecording() }
        }
        val again = Button(this).apply {
            text = "重講"
            textSize = 18f
            gravity = Gravity.CENTER
            setOnClickListener { begin() }
        }
        confirm = Button(this).apply {
            text = "確定"
            textSize = 18f
            gravity = Gravity.CENTER
            setOnClickListener { send() }
        }
        buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            visibility = View.GONE
            addView(again, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(confirm, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        }
        column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            // 圓形錶面：左右與上下都留白，按鈕才不會被邊緣切掉
            setPadding(56, 70, 56, 70)
            addView(label, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(buttons, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        setContentView(column)
        file = File(cacheDir, "voice.m4a")
        if (BridgeService.instance?.link?.canSendToPhone != true) {
            finishWith("尚未連上 iPhone 的工具箱")
            return
        }
        current = this
        // 先確認 iPhone 端還在聽，錄音期間若發現訂閱失效會自動修復
        BridgeService.instance?.link?.probe(10_000)
        // 測試用：當作 iPhone 沒回應，走一次自動修復
        if (intent.getBooleanExtra("heal", false)) { BridgeService.instance?.link?.debugHeal(); finish(); return }
        // 測試用：顯示一份假的候選地點清單
        if (intent.getBooleanExtra("choicedemo", false)) {
            ChoiceActivity.open(this, "{\"t\":\"choices\",\"q\":\"工研院\",\"items\":[" +
                "{\"n\":\"工業技術研究院中興院區\",\"d\":\"310台灣新竹縣竹東鎮中興路四段195號\",\"m\":3200}," +
                "{\"n\":\"工研院光復院區\",\"d\":\"300台灣新竹市東區光復路二段321號\",\"m\":8540}," +
                "{\"n\":\"工研院六甲院區\",\"d\":\"734台灣台南市六甲區工研路8號\",\"m\":152000}," +
                "{\"n\":\"工研院宿舍\",\"d\":\"\",\"m\":420}]}")
            finish()
            return
        }
        // 測試用：顯示一段假的導航，檢查恆亮與叫回
        if (intent.getBooleanExtra("tripdemo", false)) {
            BridgeService.instance?.tripDisplay?.receive(org.json.JSONObject(
                "{\"trip\":\"demo\",\"state\":\"guiding\",\"arrow\":\"↱\",\"meters\":250,\"text\":\"向右轉進入中山北路二段，然後靠左行駛接民權東路\",\"path\":[0,0,0,120,60,180,160,180],\"turn\":[0,120]}"))
            finish()
            return
        }
        // 導航進行中：先問要回到導航畫面、結束，還是換目的地
        if (!intent.hasExtra("demo") && BridgeService.instance?.tripDisplay?.active == true) {
            showTripMenu()
            return
        }
        // 檢查版面用：直接顯示確認畫面，不錄音
        intent.getStringExtra("demo")?.let { onHeard(it, ""); return }
        beginOrAsk()
    }

    private fun beginOrAsk() {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            begin()
        } else {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
        }
    }

    private fun showTripMenu() {
        val menu = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(70, 60, 70, 60)
        }
        fun item(title: String, action: () -> Unit) = menu.addView(Button(this).apply {
            text = title
            textSize = 18f
            gravity = Gravity.CENTER
            setOnClickListener { action() }
        }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        item("回到導航") {
            BridgeService.instance?.tripDisplay?.showCurrent()
            finish()
        }
        item("換目的地") {
            setContentView(column)
            beginOrAsk()
        }
        item("結束導航") {
            val sent = BridgeService.instance?.link?.sendToPhone("{\"t\":\"navigate_stop\"}") == true
            finishWith(if (sent) "已結束導航" else "尚未連上 iPhone 的工具箱")
        }
        setContentView(menu)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) begin() else finishWith("需要麥克風權限")
    }

    // ---------------------------------------------------------------- 錄音

    private fun begin() {
        handler.removeCallbacksAndMessages(null)
        release()
        buttons.visibility = View.GONE
        floor = 0
        spoke = false
        quietSince = 0
        heard = ""
        try {
            recorder = MediaRecorder(this).apply {
                setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioSamplingRate(16_000)
                setAudioChannels(1)
                setAudioEncodingBitRate(16_000)
                setOutputFile(file.absolutePath)
                prepare()
                start()
            }
        } catch (e: Exception) {
            release()
            finishWith("無法錄音")
            return
        }
        startedAt = SystemClock.elapsedRealtime()
        label.text = "請說目的地\n\n說完會自動送出\n點一下可提早送出"
        buzz(50)
        handler.postDelayed(tick, TICK_MS)
    }

    /** 聽到聲音後安靜一段時間就結束；最長錄 [MAX_MS]。 */
    private val tick = object : Runnable {
        override fun run() {
            val amplitude = try { recorder?.maxAmplitude ?: 0 } catch (_: RuntimeException) { 0 }
            val now = SystemClock.elapsedRealtime()
            val elapsed = now - startedAt
            if (elapsed < 450) {
                floor = maxOf(floor, amplitude)
            } else if (amplitude > maxOf(2500, floor * 2)) {
                spoke = true
                quietSince = 0
            } else if (spoke) {
                if (quietSince == 0L) quietSince = now
                if (now - quietSince > QUIET_MS) {
                    finishRecording()
                    return
                }
            }
            if (elapsed > MAX_MS) finishRecording() else handler.postDelayed(this, TICK_MS)
        }
    }

    private fun finishRecording() {
        if (recorder == null) return
        handler.removeCallbacks(tick)
        val elapsed = SystemClock.elapsedRealtime() - startedAt
        val ok = try { recorder?.stop(); true } catch (_: RuntimeException) { false }
        release()
        if (!ok || elapsed < 700) {
            file.delete()
            showProblem("太短了，請再說一次")
            return
        }
        val audio = file.readBytes()
        file.delete()
        if (BridgeService.instance?.link?.sendVoice(audio) != true) {
            finishWith("尚未連上 iPhone 的工具箱")
            return
        }
        buzz(120)
        label.text = "iPhone 辨識中…"
        handler.postDelayed({ showProblem("iPhone 沒有回應\n請確認工具箱已開啟並允許語音辨識") }, REPLY_TIMEOUT_MS)
    }

    private fun release() {
        try { recorder?.release() } catch (_: RuntimeException) {}
        recorder = null
    }

    // ---------------------------------------------------------------- 確認

    /** iPhone 傳回辨識結果。 */
    private fun onHeard(text: String, problem: String) {
        if (recorder != null) return
        handler.removeCallbacksAndMessages(null)
        if (text.isBlank() || VoiceCommand.toMessage(text) == null) {
            showProblem(problem.ifBlank { "沒聽清楚，請再說一次" })
            return
        }
        heard = text
        label.text = "聽到：\n「$text」"
        confirm.visibility = View.VISIBLE
        buttons.visibility = View.VISIBLE
        buzz(60)
        // 一直沒按就離開，不會自己送出
        handler.postDelayed({ finishWith("沒有送出") }, CONFIRM_TIMEOUT_MS)
    }

    private fun showProblem(text: String) {
        handler.removeCallbacksAndMessages(null)
        label.text = text
        confirm.visibility = View.GONE
        buttons.visibility = View.VISIBLE
        buzz(200)
        handler.postDelayed({ finish() }, CONFIRM_TIMEOUT_MS)
    }

    private fun send() {
        val message = VoiceCommand.toMessage(heard) ?: return
        if (VoiceEngine.useWatchMaps(this) && !message.contains("navigate_stop")) {
            // 交給手錶內建的 Google 地圖：手錶自己要能上網（Wi-Fi 或熱點）
            val place = android.net.Uri.encode(VoiceCommand.destination(heard))
            val maps = android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("google.navigation:q=$place&mode=l"))
                .setPackage("com.google.android.apps.maps")
            try {
                startActivity(maps)
                finish()
            } catch (_: android.content.ActivityNotFoundException) {
                finishWith("這支手錶沒有 Google 地圖")
            }
            return
        }
        val sent = BridgeService.instance?.link?.sendToPhone(message) == true
        finishWith(
            when {
                !sent -> "尚未連上 iPhone 的工具箱"
                message.contains("navigate_stop") -> "已結束導航"
                else -> "開始導航"
            },
        )
    }

    override fun onStop() {
        super.onStop()
        // 離開畫面：不送出任何東西
        handler.removeCallbacksAndMessages(null)
        release()
        file.delete()
        if (!isFinishing) finish()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (current === this) current = null
    }

    private fun buzz(ms: Long) {
        getSystemService(Vibrator::class.java)?.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
    }

    private fun finishWith(text: String) {
        Toast.makeText(this, text, Toast.LENGTH_LONG).show()
        finish()
    }

    companion object {
        private const val REQUEST = 7
        private const val TICK_MS = 150L
        private const val QUIET_MS = 1300L
        private const val MAX_MS = 8000L
        private const val REPLY_TIMEOUT_MS = 25_000L
        private const val CONFIRM_TIMEOUT_MS = 30_000L

        private var current: VoiceNavActivity? = null

        /** BridgeService 收到 iPhone 的辨識結果時呼叫。 */
        fun deliver(text: String, problem: String) {
            val activity = current ?: return
            activity.runOnUiThread { activity.onHeard(text, problem) }
        }
    }
}

/** 語音導航確定後使用哪一邊：iPhone 的 Apple 地圖（預設，只靠藍牙），或手錶內建的 Google 地圖（手錶要上網）。 */
object VoiceEngine {
    private const val KEY = "watch_maps"

    private fun prefs(ctx: android.content.Context) = ctx.getSharedPreferences("voice", android.content.Context.MODE_PRIVATE)

    fun useWatchMaps(ctx: android.content.Context) = prefs(ctx).getBoolean(KEY, false)

    fun toggle(ctx: android.content.Context) {
        prefs(ctx).edit().putBoolean(KEY, !useWatchMaps(ctx)).apply()
    }

    fun label(ctx: android.content.Context) =
        if (useWatchMaps(ctx)) "語音導航用：手錶 Google 地圖（需上網）" else "語音導航用：iPhone Apple 地圖"
}

/** 把文字轉成送給 iPhone 的導航訊息。純文字處理，可在電腦上測試。 */
object VoiceCommand {
    private val stopWords = listOf("結束導航", "停止導航", "取消導航", "不用導航", "關閉導航")
    private val prefixes = listOf("幫我導航到", "幫我導航去", "導航到", "導航去", "帶我去", "帶我到", "我要去", "我要到", "我想去", "幫我找", "去", "到", "找")

    /** 去掉「導航到」這類開頭與句尾標點，留下地點。 */
    fun destination(heard: String): String {
        var text = heard.trim().trimEnd('。', '，', '！', '？', '.', ',', '!', '?')
        for (prefix in prefixes) {
            if (text.startsWith(prefix) && text.length > prefix.length) {
                text = text.removePrefix(prefix).trim()
                break
            }
        }
        return text
    }

    fun toMessage(heard: String): String? {
        val text = heard.trim()
        if (text.isEmpty()) return null
        if (stopWords.any { text.contains(it) }) return "{\"t\":\"navigate_stop\"}"
        val place = destination(text)
        if (place.isEmpty()) return null
        val escaped = place.replace("\\", "\\\\").replace("\"", "\\\"")
        return "{\"t\":\"navigate\",\"q\":\"$escaped\",\"mode\":\"scooter\"}"
    }
}
