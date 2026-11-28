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
import android.widget.TextView

/**
 * 相機快門（實驗性）。手錶暫時把自己當成藍牙遙控器，送出「音量加」；
 * iPhone 的相機 App 開著時，音量鍵就是快門。只有這個畫面開著時才會註冊，離開就解除。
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
                        BluetoothProfile.STATE_CONNECTED -> "已就緒。請在 iPhone 開啟相機"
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
                "Watch7 Shutter", "Camera shutter", "Watch7 Bridge",
                BluetoothHidDevice.SUBCLASS1_COMBO, DESCRIPTOR,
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
            gravity = Gravity.CENTER
            setPadding(pad, pad, pad, pad)
        }
        status = TextView(this).apply {
            textSize = 13f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 16)
        }
        col.addView(status)
        col.addView(Button(this).apply {
            text = "快門"
            textSize = 22f
            setOnClickListener { shutter(0) }
        })
        col.addView(Button(this).apply {
            text = "3 秒後拍"
            setOnClickListener { shutter(3000) }
        })
        setContentView(col)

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

    private fun shutter(delayMs: Long) {
        val device = hid
        val phone = host
        if (device == null || phone == null || !connected) {
            setStatus("尚未連上 iPhone")
            return
        }
        if (delayMs > 0) setStatus("${delayMs / 1000} 秒後拍照…")
        main.postDelayed({
            device.sendReport(phone, 0, byteArrayOf(VOLUME_UP))
            main.postDelayed({
                device.sendReport(phone, 0, byteArrayOf(0))
                setStatus("已送出快門")
            }, 80)
        }, delayMs)
    }

    private companion object {
        const val VOLUME_UP: Byte = 0x01

        /** 消費性控制裝置：bit0 音量加、bit1 音量減，其餘填充。 */
        val DESCRIPTOR = byteArrayOf(
            0x05, 0x0C, 0x09, 0x01, 0xA1.toByte(), 0x01,
            0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95.toByte(), 0x02,
            0x09, 0xE9.toByte(), 0x09, 0xEA.toByte(), 0x81.toByte(), 0x02,
            0x95.toByte(), 0x06, 0x81.toByte(), 0x01,
            0xC0.toByte(),
        )
    }
}
