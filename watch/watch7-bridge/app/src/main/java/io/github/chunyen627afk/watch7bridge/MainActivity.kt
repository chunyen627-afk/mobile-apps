package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.github.chunyen627afk.watch7bridge.ancs.Ams
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 狀態與操作畫面：連線狀態、iPhone 電量、媒體控制、配對。 */
class MainActivity : Activity() {

    private lateinit var status: TextView
    private lateinit var info: TextView
    private lateinit var media: TextView
    private lateinit var companion: TextView
    private lateinit var repair: Button
    private var askedSteps = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (resources.displayMetrics.density * 28).toInt()
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(pad, pad, pad, pad)
        }
        status = text(col, 16f)
        repair = button(col, "修復 iPhone 配對") {
            android.app.AlertDialog.Builder(this).setTitle("重新建立配對")
                .setMessage("請先在 iPhone 藍牙設定中忽略舊手錶。準備好後按「開始配對」，再到 iPhone 藍牙清單點選手錶，並開啟分享系統通知。")
                .setNegativeButton("取消", null).setPositiveButton("開始配對") { _, _ ->
                    svc()?.link?.let { if (it.state == LinkState.BOND_LOST) { it.forget(); it.startPairing() } }
                }.show()
        }
        repair.visibility = android.view.View.GONE
        info = text(col, 13f)
        media = text(col, 13f)
        companion = text(col, 13f)

        val row = LinearLayout(this).apply { gravity = Gravity.CENTER }
        button(row, "⏮") { svc()?.link?.mediaCommand(Ams.CMD_PREVIOUS) }
        button(row, "⏯") { svc()?.link?.mediaCommand(Ams.CMD_TOGGLE) }
        button(row, "⏭") { svc()?.link?.mediaCommand(Ams.CMD_NEXT) }
        col.addView(row)

        button(col, "語音導航") { startActivity(Intent(this, VoiceNavActivity::class.java)) }
        // 語音說完並確定後，要交給哪一邊導航
        lateinit var engine: Button
        engine = button(col, VoiceEngine.label(this)) {
            VoiceEngine.toggle(this)
            engine.text = VoiceEngine.label(this)
        }
        button(col, "同步天氣與行程") { svc()?.link?.syncFromScreen() }
        button(col, "尋找 iPhone") {
            val sent = svc()?.link?.sendToPhone("{\"t\":\"find\"}") == true
            android.widget.Toast.makeText(
                this,
                if (sent) "已請 iPhone 響鈴" else "尚未連上工具箱，請先在 iPhone 開啟手錶連結",
                android.widget.Toast.LENGTH_SHORT,
            ).show()
        }
        button(col, "運動 GPS") { startActivity(Intent(this, WorkoutGpsActivity::class.java)) }
        button(col, "手錶導航") { startActivity(Intent(this, NavActivity::class.java)) }
        button(col, "心跳與睡眠紀錄") {
            when {
                !HealthMonitor.hasPermission(this) -> requestPermissions(arrayOf(HealthMonitor.HEART_PERMISSION), 4)
                !HealthMonitor.hasBackgroundPermission(this) -> requestPermissions(arrayOf(HealthMonitor.BACKGROUND_PERMISSION), 5)
                else -> {
                    HealthMonitor.register(this)
                    android.widget.Toast.makeText(
                        this,
                        if (HealthMonitor.lastBpm > 0) "紀錄中，最近心跳 ${HealthMonitor.lastBpm}" else "紀錄中，資料會在同步時傳到 iPhone",
                        android.widget.Toast.LENGTH_LONG,
                    ).show()
                }
            }
        }
        button(col, "手機相機（取景與拍照）") { startActivity(Intent(this, PhoneCameraActivity::class.java)) }
        button(col, "相機快門與播放鍵") { startActivity(Intent(this, CameraActivity::class.java)) }
        button(col, "匯入 iPhone 聯絡人") { importContacts() }
        button(col, "LINE 訊息") { startActivity(Intent(this, LineMessagesActivity::class.java)) }
        button(col, "通知開關") { startActivity(Intent(this, AppsActivity::class.java)) }
        button(col, "重新連線") { svc()?.link?.rediscoverPhone() }
        button(col, "配對 iPhone") { svc()?.link?.startPairing() }
        button(col, "清除配對") { svc()?.link?.forget() }
        text(col, 11f).text =
            "配對後請在 iPhone「設定→藍牙」點這支手錶旁的資訊鈕，開啟「分享系統通知」。\n" +
            "並把本 App 從手錶電池設定的「休眠中的應用程式」移除。"

        setContentView(ScrollView(this).apply { addView(col) })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        showRequestedTrip()
    }

    private fun showRequestedTrip() {
        if (intent.getBooleanExtra("showTrip", false)) {
            intent.removeExtra("showTrip")
            svc()?.tripDisplay?.showCurrent()
        }
    }

    override fun onResume() {
        super.onResume()
        showRequestedTrip()
        if (BridgeService.hasPermissions(this)) {
            BridgeService.start(this)
        } else {
            requestPermissions(BridgeService.REQUIRED_PERMISSIONS, 1)
        }
        // 步數是選用功能：沒有授權也不影響通知
        if (BridgeService.hasPermissions(this) &&
            checkSelfPermission(android.Manifest.permission.ACTIVITY_RECOGNITION) != android.content.pm.PackageManager.PERMISSION_GRANTED &&
            !askedSteps
        ) {
            askedSteps = true
            requestPermissions(arrayOf(android.Manifest.permission.ACTIVITY_RECOGNITION), 2)
        }
        BridgeService.onChanged = { runOnUiThread { refresh() } }
        refresh()
    }

    override fun onPause() {
        BridgeService.onChanged = null
        super.onPause()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (BridgeService.hasPermissions(this)) BridgeService.start(this)
        svc()?.steps?.start()
        if (requestCode in setOf(2, 4, 5)) HealthMonitor.register(this)
        if (requestCode == 3 && ContactsWriter.hasPermission(this)) importContacts()
        if (requestCode == 4 && HealthMonitor.hasPermission(this)) {
            HealthMonitor.register(this)
            // 背景讀取要另外問一次，系統不允許兩個一起問
            if (!HealthMonitor.hasBackgroundPermission(this)) requestPermissions(arrayOf(HealthMonitor.BACKGROUND_PERMISSION), 5)
        }
        refresh()
    }

    private fun svc() = BridgeService.instance

    private fun importContacts() {
        if (!ContactsWriter.hasPermission(this)) {
            requestPermissions(
                arrayOf(android.Manifest.permission.READ_CONTACTS, android.Manifest.permission.WRITE_CONTACTS), 3,
            )
            return
        }
        val message = when {
            !ContactsWriter.hasPending(this) -> "還沒有收到聯絡人。請在 iPhone 工具箱按「同步聯絡人」"
            else -> "已匯入 ${ContactsWriter.applyPending(this)} 位聯絡人"
        }
        svc()?.contactsText = message
        android.widget.Toast.makeText(this, message, android.widget.Toast.LENGTH_LONG).show()
        refresh()
    }

    private fun refresh() {
        val s = svc()
        repair.visibility = if (s?.link?.state == LinkState.BOND_LOST) android.view.View.VISIBLE else android.view.View.GONE
        if (s == null) {
            status.text = if (BridgeService.hasPermissions(this)) "啟動中" else "需要藍牙與通知權限"
            info.text = ""
            media.text = ""
            companion.text = ""
            return
        }
        status.text = s.stateText
        val last = s.link.lastReadyAt
        info.text = buildString {
            if (s.battery >= 0) append("iPhone 電量 ${s.battery}%\n")
            if (s.steps.today >= 0) append("今日 ${s.steps.today} 步\n")
            if (s.contactsText.isNotBlank()) append(s.contactsText + "\n")
            val clock = SimpleDateFormat("MM/dd HH:mm:ss", Locale.TAIWAN)
            if (last > 0) append("藍牙服務上次連線 " + clock.format(Date(last)))
            if (s.lastSnapshotAt > 0) append("\n工具箱上次更新 " + clock.format(Date(s.lastSnapshotAt)))
        }
        companion.text = when {
            !s.companionAvailable -> "尚未連上工具箱。手錶會自動重試；也可在 iPhone 開啟「手錶連結」。"
            s.weatherText.isBlank() && s.eventText.isBlank() -> "尚未收到天氣與行程"
            else -> listOf(s.weatherText, s.eventText).filter { it.isNotBlank() }.joinToString("\n")
        }
        media.text = when {
            s.trackTitle.isBlank() -> "沒有正在播放的媒體"
            else -> (if (s.playing) "▶ " else "⏸ ") + s.trackTitle +
                (if (s.trackArtist.isBlank()) "" else "\n" + s.trackArtist) +
                (if (s.queueIndex >= 0 && s.queueCount > 1) "\n第 ${s.queueIndex + 1} 首／共 ${s.queueCount} 首" else "")
        }
    }

    private fun text(parent: LinearLayout, size: Float) = TextView(this).apply {
        textSize = size
        gravity = Gravity.CENTER
        setPadding(0, 8, 0, 8)
        parent.addView(this)
    }

    private fun button(parent: LinearLayout, label: String, onClick: () -> Unit) = Button(this).apply {
        text = label
        setOnClickListener { onClick() }
        parent.addView(this)
    }
}
