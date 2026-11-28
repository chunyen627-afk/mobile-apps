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
import android.view.WindowManager
import android.widget.TextView
import android.widget.Toast
import java.io.File

/**
 * 語音導航：打開就開始錄音，說完自動停止，把錄音經藍牙交給 iPhone。
 * 辨識、找地點、規劃路線都在 iPhone 上做，手錶不需要上網。
 * 有自己的圖示，可以指定給「按兩下主畫面鍵」，騎車時不用看螢幕。
 */
class VoiceNavActivity : Activity() {

    private val handler = Handler(Looper.getMainLooper())
    private var recorder: MediaRecorder? = null
    private lateinit var file: File
    private lateinit var label: TextView
    private var startedAt = 0L
    private var floor = 0
    private var spoke = false
    private var quietSince = 0L
    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        label = TextView(this).apply {
            gravity = Gravity.CENTER
            textSize = 20f
            setPadding(40, 40, 40, 40)
            setOnClickListener { finishRecording() }
        }
        setContentView(label)
        file = File(cacheDir, "voice.m4a")
        if (BridgeService.instance?.link?.canSendToPhone != true) {
            finishWith("尚未連上 iPhone 的工具箱")
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            begin()
        } else {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) begin() else finishWith("需要麥克風權限")
    }

    private fun begin() {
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
        if (done || recorder == null) return
        done = true
        handler.removeCallbacks(tick)
        val elapsed = SystemClock.elapsedRealtime() - startedAt
        val ok = try { recorder?.stop(); true } catch (_: RuntimeException) { false }
        release()
        if (!ok || elapsed < 700) {
            file.delete()
            finishWith("太短了，請再說一次")
            return
        }
        val audio = file.readBytes()
        file.delete()
        val sent = BridgeService.instance?.link?.sendVoice(audio) == true
        buzz(120)
        finishWith(if (sent) "已送出，iPhone 辨識中" else "尚未連上 iPhone 的工具箱")
    }

    private fun release() {
        try { recorder?.release() } catch (_: RuntimeException) {}
        recorder = null
    }

    override fun onStop() {
        super.onStop()
        if (!done && recorder != null) {
            // 錄到一半離開：不送出
            done = true
            handler.removeCallbacks(tick)
            release()
            file.delete()
            finish()
        }
    }

    private fun buzz(ms: Long) {
        getSystemService(Vibrator::class.java)?.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE))
    }

    private fun finishWith(text: String) {
        Toast.makeText(this, text, Toast.LENGTH_LONG).show()
        finish()
    }

    private companion object {
        const val REQUEST = 7
        const val TICK_MS = 150L
        const val QUIET_MS = 1300L
        const val MAX_MS = 8000L
    }
}

/** 把文字轉成送給 iPhone 的導航訊息。純文字處理，可在電腦上測試。 */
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
