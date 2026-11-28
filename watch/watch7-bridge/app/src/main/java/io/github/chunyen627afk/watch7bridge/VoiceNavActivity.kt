package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.speech.RecognizerIntent
import android.widget.Toast

/**
 * 語音導航：打開就開始聽，說出目的地後交給 iPhone 規劃路線，手錶接著顯示轉彎。
 * 有自己的圖示，可以在手錶設定裡指定給按鍵（例如按兩下主畫面鍵），騎車時不用看螢幕。
 */
class VoiceNavActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return
        val listen = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-TW")
            // 這支手錶沒有中文離線語言包：要求離線會直接顯示「無法使用語音搜尋功能」，所以預設走連網辨識。
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, intent.getBooleanExtra("offline", false))
            .putExtra(RecognizerIntent.EXTRA_PROMPT, "要導航到哪裡？")
        // 手錶上有兩個程式能聽寫，不指定會跳出選擇畫面；騎車時不能多點一下，固定用 Google 語音。
        val google = Intent(listen).setPackage("com.google.android.tts")
        try {
            startActivityForResult(if (google.resolveActivity(packageManager) != null) google else listen, REQUEST)
        } catch (_: android.content.ActivityNotFoundException) {
            finishWith("這支手錶沒有語音輸入")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST) return
        val heard = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull().orEmpty()
        val message = VoiceCommand.toMessage(heard)
        if (resultCode != RESULT_OK || message == null) {
            finishWith("沒有聽清楚")
            return
        }
        val sent = BridgeService.instance?.link?.sendToPhone(message) == true
        finishWith(
            when {
                !sent -> "尚未連上 iPhone 的工具箱"
                message.contains("navigate_stop") -> "已結束導航"
                else -> "導航到「${VoiceCommand.destination(heard)}」"
            },
        )
    }

    private fun finishWith(text: String) {
        Toast.makeText(this, text, Toast.LENGTH_LONG).show()
        finish()
    }

    private companion object {
        const val REQUEST = 7
    }
}

/** 把聽到的話轉成送給 iPhone 的訊息。純文字處理，可在電腦上測試。 */
object VoiceCommand {
    private val stopWords = listOf("結束導航", "停止導航", "取消導航", "不用導航")
    private val prefixes = listOf("幫我導航到", "幫我導航去", "導航到", "導航去", "帶我去", "帶我到", "我要去", "我要到", "幫我找", "去", "到", "找")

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
