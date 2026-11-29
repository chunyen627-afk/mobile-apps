package io.github.chunyen627afk.watch7bridge

import android.content.Context
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Log
import androidx.health.services.client.HealthServices
import androidx.health.services.client.PassiveListenerService
import androidx.health.services.client.data.DataPointContainer
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.HeartRateAccuracy
import androidx.health.services.client.data.PassiveListenerConfig
import androidx.health.services.client.data.UserActivityInfo
import androidx.health.services.client.data.UserActivityState
import java.io.File
import java.time.Instant

/**
 * 心跳與睡眠：向系統的健康服務登記「被動接收」。系統自己決定何時量、批次送來，
 * 我們不用一直開著感測器，也不用讓處理器保持清醒。資料先存在手錶，下次同步時交給 iPhone。
 */
object HealthMonitor {
    private const val TAG = "Watch7Bridge"
    const val HEART_PERMISSION = "android.permission.health.READ_HEART_RATE"
    const val BACKGROUND_PERMISSION = "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND"

    private var buffer: HealthBuffer? = null
    private var registered = false

    /** 最近一次心跳（每分鐘跳動次數）與時間；還沒有時為 0。 */
    var lastBpm = 0
        private set
    var lastAtMs = 0L
        private set

    fun hasPermission(ctx: Context) = ctx.checkSelfPermission(HEART_PERMISSION) == PackageManager.PERMISSION_GRANTED

    fun hasBackgroundPermission(ctx: Context) =
        ctx.checkSelfPermission(BACKGROUND_PERMISSION) == PackageManager.PERMISSION_GRANTED

    /** 有權限就登記；重複呼叫沒有副作用。重開機後登記會消失，由服務啟動時再登記一次。 */
    fun register(ctx: Context) {
        if (registered || !hasPermission(ctx)) return
        val app = ctx.applicationContext
        val config = PassiveListenerConfig.builder()
            .setDataTypes(setOf(DataType.HEART_RATE_BPM))
            .setShouldUserActivityInfoBeRequested(true)
            .build()
        try {
            val future = HealthServices.getClient(app).passiveMonitoringClient
                .setPassiveListenerServiceAsync(HealthPassiveService::class.java, config)
            future.addListener({
                try {
                    future.get()
                    registered = true
                    Log.i(TAG, "health: passive listener registered")
                } catch (e: Exception) {
                    Log.w(TAG, "health: register failed ${e.message}")
                }
            }, app.mainExecutor)
        } catch (e: RuntimeException) {
            Log.w(TAG, "health: register failed ${e.message}")
        }
    }

    @Synchronized
    private fun buffer(ctx: Context): HealthBuffer {
        buffer?.let { return it }
        val file = file(ctx)
        val loaded = if (file.exists()) HealthBuffer.parse(runCatching { file.readText() }.getOrDefault("")) else HealthBuffer()
        buffer = loaded
        return loaded
    }

    private fun file(ctx: Context) = File(ctx.filesDir, "health.txt")

    @Synchronized
    private fun save(ctx: Context) {
        val b = buffer ?: return
        runCatching { file(ctx).writeText(b.serialize()) }
    }

    @Synchronized
    fun onHeartRates(ctx: Context, samples: List<Pair<Long, Int>>) {
        if (samples.isEmpty()) return
        val b = buffer(ctx)
        for ((time, bpm) in samples) {
            b.addHeartRate(time, bpm)
            if (time >= lastAtMs) { lastAtMs = time; lastBpm = bpm }
        }
        save(ctx)
        Log.i(TAG, "health: ${samples.size} heart samples, last ${samples.last().second}")
    }

    @Synchronized
    fun onState(ctx: Context, timeMs: Long, state: Int) {
        buffer(ctx).addState(timeMs, state)
        save(ctx)
        Log.i(TAG, "health: state $state")
    }

    /** 要交給 iPhone 的下一批；沒有就回傳 null。 */
    @Synchronized
    fun nextMessage(ctx: Context): String? = buffer(ctx).nextMessage(System.currentTimeMillis())

    /** iPhone 確認存好了。回傳是否還有下一批。 */
    @Synchronized
    fun acknowledge(ctx: Context, hrTo: Long, slTo: Long): Boolean {
        val more = buffer(ctx).acknowledge(hrTo, slTo, System.currentTimeMillis())
        save(ctx)
        return more
    }
}

/** 系統健康服務送資料來時會啟動這個服務（App 沒在執行也會）。 */
class HealthPassiveService : PassiveListenerService() {

    override fun onNewDataPointsReceived(dataPoints: DataPointContainer) {
        val boot = Instant.ofEpochMilli(System.currentTimeMillis() - SystemClock.elapsedRealtime())
        val samples = dataPoints.getData(DataType.HEART_RATE_BPM).mapNotNull { point ->
            val accuracy = (point.accuracy as? HeartRateAccuracy)?.sensorStatus
            // 沒戴在手上或讀數不可靠的不要
            if (accuracy == HeartRateAccuracy.SensorStatus.NO_CONTACT ||
                accuracy == HeartRateAccuracy.SensorStatus.UNRELIABLE
            ) return@mapNotNull null
            val bpm = point.value.toInt()
            if (bpm <= 0) null else point.getTimeInstant(boot).toEpochMilli() to bpm
        }
        HealthMonitor.onHeartRates(applicationContext, samples)
    }

    override fun onUserActivityInfoReceived(info: UserActivityInfo) {
        val state = when (info.userActivityState) {
            UserActivityState.USER_ACTIVITY_ASLEEP -> 1
            UserActivityState.USER_ACTIVITY_PASSIVE -> 0
            UserActivityState.USER_ACTIVITY_EXERCISE -> 2
            else -> return
        }
        HealthMonitor.onState(applicationContext, info.stateChangeTime.toEpochMilli(), state)
    }
}
