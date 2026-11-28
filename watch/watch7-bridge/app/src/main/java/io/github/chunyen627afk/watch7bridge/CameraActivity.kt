package io.github.chunyen627afk.watch7bridge

import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * 手機遙控（實驗性）。手錶暫時把自己當成藍牙遙控器：
 * - 快門：送出「音量加」，iPhone 相機開著時就是快門。
 * - 播放控制：播放／暫停、上一個、下一個。
 * 只有這個畫面開著時才會註冊，離開就解除。
 */
@SuppressLint("MissingPermission")
class CameraActivity : Activity() {

    private val main = Handler(Looper.getMainLooper())
    private lateinit var status: TextView
    private var hid: BluetoothHidDevice? = null
    private var host: BluetoothDevice? = null
    private var connected = false

    private val callback = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            main.post {
                if (!registered) {
                    setStatus("無法註冊成遙控器")
                    return@post
                }
                val phone = host
                if (phone == null) {
                    setStatus("找不到已配對的 iPhone")
                } else {
                    setStatus("連線到 iPhone 中…")
                    hid?.connect(phone)
                }
            }
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            main.post {
                connected = state == BluetoothProfile.STATE_CONNECTED
                setStatus(
                    when (state) {
                        BluetoothProfile.STATE_CONNECTED -> "已就緒"
                        BluetoothProfile.STATE_CONNECTING -> "連線到 iPhone 中…"
                        else -> "尚未連上 iPhone"
                    },
                )
            }
        }
    }

    private val proxyListener = object : BluetoothProfile.ServiceListener {
        override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
            val device = proxy as BluetoothHidDevice
            hid = device
            val sdp = BluetoothHidDeviceAppSdpSettings(
                "Watch7 Remote", "Remote", "Watch7 Bridge",
                BluetoothHidDevice.SUBCLASS1_COMBO, RemoteReports.DESCRIPTOR,
            )
            if (!device.registerApp(sdp, null, null, mainExecutor, callback)) setStatus("無法註冊成遙控器")
        }

        override fun onServiceDisconnected(profile: Int) {
            hid = null
            connected = false
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (resources.displayMetrics.density * 28).toInt()
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(pad, pad, pad, pad)
        }
        status = TextView(this).apply {
            textSize = 13f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 12)
        }
        col.addView(status)

        fun row(vararg items: Pair<String, () -> Unit>) {
            val line = LinearLayout(this).apply { gravity = Gravity.CENTER }
            for ((label, action) in items) {
                line.addView(Button(this).apply {
                    text = label
                    setOnClickListener { action() }
                })
            }
            col.addView(line)
        }
        row("⏮" to { key(RemoteReports.KEY_PREVIOUS) }, "⏯" to { key(RemoteReports.KEY_PLAY_PAUSE) }, "⏭" to { key(RemoteReports.KEY_NEXT) })
        row("快門" to { key(RemoteReports.KEY_VOLUME_UP) }, "3 秒後拍" to {
            setStatus("3 秒後拍照…")
            main.postDelayed({ key(RemoteReports.KEY_VOLUME_UP) }, 3000)
        })
        col.addView(TextView(this).apply {
            textSize = 11f
            gravity = Gravity.CENTER
            text = "快門要先開 iPhone 相機。"
        })
        val scroller = ScrollView(this).apply { addView(col) }
        setContentView(scroller)
        val adapter = getSystemService(BluetoothManager::class.java).adapter
        host = adapter?.bondedDevices?.firstOrNull { (it.name ?: "").contains("iPhone", ignoreCase = true) }
        setStatus("準備中…")
        if (adapter == null || !adapter.getProfileProxy(this, proxyListener, BluetoothProfile.HID_DEVICE)) {
            setStatus("這支手錶不支援遙控器模式")
        }
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        val device = hid
        if (device != null) {
            host?.let { runCatching { device.disconnect(it) } }
            runCatching { device.unregisterApp() }
            getSystemService(BluetoothManager::class.java).adapter
                ?.closeProfileProxy(BluetoothProfile.HID_DEVICE, device)
        }
        super.onDestroy()
    }

    private fun setStatus(text: String) {
        status.text = text
    }

    private fun ready(): Pair<BluetoothHidDevice, BluetoothDevice>? {
        val device = hid
        val phone = host
        if (device == null || phone == null || !connected) {
            setStatus("尚未連上 iPhone")
            return null
        }
        return device to phone
    }

    /** 按一下消費性控制鍵：送出按下，80 毫秒後放開。 */
    private fun key(bit: Int) {
        val (device, phone) = ready() ?: return
        device.sendReport(phone, RemoteReports.ID_CONSUMER, byteArrayOf(bit.toByte()))
        main.postDelayed({ device.sendReport(phone, RemoteReports.ID_CONSUMER, byteArrayOf(0)) }, 80)
    }

}

/** 遙控器的報告格式。純資料，可在電腦上測試。 */
object RemoteReports {
    const val ID_CONSUMER = 1

    const val KEY_VOLUME_UP = 1
    const val KEY_VOLUME_DOWN = 2
    const val KEY_PLAY_PAUSE = 4
    const val KEY_NEXT = 8
    const val KEY_PREVIOUS = 16

    val DESCRIPTOR: ByteArray = intArrayOf(
        // 消費性控制（報告 1）：音量加、音量減、播放暫停、下一個、上一個
        0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, ID_CONSUMER,
        0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x05,
        0x09, 0xE9, 0x09, 0xEA, 0x09, 0xCD, 0x09, 0xB5, 0x09, 0xB6,
        0x81, 0x02, 0x95, 0x03, 0x81, 0x01, 0xC0,
    ).map { it.toByte() }.toByteArray()
}
