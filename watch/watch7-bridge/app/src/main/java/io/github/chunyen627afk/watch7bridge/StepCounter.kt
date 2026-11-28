package io.github.chunyen627afk.watch7bridge

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import java.time.LocalDate

/**
 * 今日步數。用系統的計步感測器（開機後累計值），每天第一次讀到時記下基準，兩者相減就是當日步數。
 * 感測器由硬體批次回報，不需要讓處理器保持清醒。沒有活動辨識權限或沒有感測器時回傳 -1。
 */
class StepCounter(private val ctx: Context) : SensorEventListener {

    private val prefs = ctx.getSharedPreferences("steps", Context.MODE_PRIVATE)
    private val sensors = ctx.getSystemService(SensorManager::class.java)
    private var registered = false

    var today = -1
        private set

    fun hasPermission(): Boolean =
        ctx.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED

    fun start() {
        if (registered || !hasPermission()) return
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) ?: return
        // 最多 5 分鐘回報一次，讓硬體自己累積
        registered = sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL, 300_000_000)
    }

    fun stop() {
        if (registered) sensors.unregisterListener(this)
        registered = false
    }

    override fun onSensorChanged(event: SensorEvent) {
        today = update(event.values[0].toLong(), LocalDate.now().toString())
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun update(total: Long, day: String): Int {
        val savedDay = prefs.getString(KEY_DAY, null)
        var base = prefs.getLong(KEY_BASE, -1)
        var carried = prefs.getInt(KEY_CARRIED, 0)
        when {
            savedDay != day -> {
                // 新的一天：從現在的累計值重新起算
                base = total
                carried = 0
            }
            base < 0 || total < base -> {
                // 重開機後累計值歸零：把重開機前已走的步數保留下來
                carried = prefs.getInt(KEY_LAST, 0)
                base = total
            }
        }
        val steps = StepMath.todaySteps(total, base, carried)
        prefs.edit()
            .putString(KEY_DAY, day)
            .putLong(KEY_BASE, base)
            .putInt(KEY_CARRIED, carried)
            .putInt(KEY_LAST, steps)
            .apply()
        return steps
    }

    private companion object {
        const val KEY_DAY = "day"
        const val KEY_BASE = "base"
        const val KEY_CARRIED = "carried"
        const val KEY_LAST = "last"
    }
}

/** 可在電腦上測試的計算。 */
object StepMath {
    fun todaySteps(total: Long, base: Long, carried: Int): Int =
        (carried + (total - base).coerceAtLeast(0)).coerceIn(0, 200_000).toInt()

    /** 回報給 iPhone 的狀態訊息。 */
    fun statusJson(battery: Int, charging: Boolean, steps: Int, atMs: Long): String =
        "{\"t\":\"status\",\"battery\":$battery,\"charging\":$charging,\"steps\":$steps,\"atMs\":$atMs}"
}
