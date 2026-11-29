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
import org.json.JSONArray
import org.json.JSONObject
import java.time.ZoneId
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
    private var registeredPermissions = -1
    private var registering = false
    private var activitySamples: ActivitySamples? = null

    @Synchronized
    internal fun activity(ctx: Context): ActivitySamples = activitySamples ?: ActivitySamples(ctx.applicationContext)
        .also { activitySamples = it }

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
        val app = ctx.applicationContext
        val motion = app.checkSelfPermission(android.Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
        val heart = hasPermission(app) && hasBackgroundPermission(app)
        val permissions = (if (motion) 1 else 0) + (if (heart) 2 else 0)
        if (permissions == 0 || registering || registeredPermissions == permissions) return
        registering = true
        val client = HealthServices.getClient(app).passiveMonitoringClient
        val capabilities = client.getCapabilitiesAsync()
        capabilities.addListener({
            try {
                val caps = capabilities.get()
                val wanted = mutableSetOf<DataType<*, *>>()
                if (heart) wanted.add(DataType.HEART_RATE_BPM)
                if (motion) wanted.addAll(listOf(DataType.STEPS_DAILY, DataType.DISTANCE_DAILY,
                    DataType.CALORIES_DAILY, DataType.FLOORS_DAILY, DataType.ELEVATION_GAIN_DAILY))
                val supported = wanted.intersect(caps.supportedDataTypesPassiveMonitoring)
                val states = motion && caps.supportedUserActivityStates.isNotEmpty()
                if (supported.isEmpty() && !states) { registering = false; return@addListener }
                val config = PassiveListenerConfig.builder().setDataTypes(supported)
                    .setShouldUserActivityInfoBeRequested(states).build()
                val future = client.setPassiveListenerServiceAsync(HealthPassiveService::class.java, config)
                future.addListener({
                    registering = false
                    try {
                        future.get()
                        registeredPermissions = permissions
                        Log.i(TAG, "health: passive types=" + supported.joinToString { it.name } + " states=$states")
                        register(app)
                    } catch (e: Exception) {
                        Log.w(TAG, "health: registration failed", e)
                    }
                }, app.mainExecutor)
            } catch (e: Exception) {
                registering = false
                Log.w(TAG, "health: capabilities unavailable", e)
            }
        }, app.mainExecutor)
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
        Log.i(TAG, "health: ${samples.size} heart samples")
    }

    @Synchronized
    fun onState(ctx: Context, timeMs: Long, state: Int) {
        buffer(ctx).addState(timeMs, state)
        save(ctx)
        Log.i(TAG, "health: state $state")
    }

    /** 要交給 iPhone 的下一批；沒有就回傳 null。 */
    @Synchronized
    fun nextMessage(ctx: Context): String? {
        val old = buffer(ctx).nextMessage(System.currentTimeMillis())
        val extra = activity(ctx).batch()
        if (extra.length() == 0) return old
        val message = old?.let(::JSONObject) ?: JSONObject().put("t", "health").put("hr", JSONArray()).put("sl", JSONArray())
        return message.put("activity", extra).toString()
    }

    /** iPhone 確認存好了。回傳是否還有下一批。 */
    @Synchronized
    fun acknowledge(ctx: Context, hrTo: Long, slTo: Long, revisions: JSONArray?): Boolean {
        val more = buffer(ctx).acknowledge(hrTo, slTo, System.currentTimeMillis())
        save(ctx)
        activity(ctx).acknowledge(revisions)
        return more || (revisions != null && activity(ctx).batch().length() > 0)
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
        val totals = HealthMonitor.activity(applicationContext)
        fun <T : Number> collect(kind: String, type: androidx.health.services.client.data.DeltaDataType<T, androidx.health.services.client.data.IntervalDataPoint<T>>) {
            for (point in dataPoints.getData(type)) {
                val start = point.getStartInstant(boot)
                val end = point.getEndInstant(boot)
                val day = (if (end > start) end.minusMillis(1) else end).atZone(ZoneId.systemDefault())
                    .toLocalDate().atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
                totals.record(kind, day, end.toEpochMilli(), point.value.toDouble())
            }
        }
        collect("steps", DataType.STEPS_DAILY)
        collect("meters", DataType.DISTANCE_DAILY)
        collect("kcal", DataType.CALORIES_DAILY)
        collect("floors", DataType.FLOORS_DAILY)
        collect("elevation", DataType.ELEVATION_GAIN_DAILY)
    }

    override fun onUserActivityInfoReceived(info: UserActivityInfo) {
        val state = when (info.userActivityState) {
            UserActivityState.USER_ACTIVITY_ASLEEP -> 1
            UserActivityState.USER_ACTIVITY_PASSIVE -> 0
            UserActivityState.USER_ACTIVITY_EXERCISE -> 2
            else -> return
        }
        val at = info.stateChangeTime.toEpochMilli()
        HealthMonitor.onState(applicationContext, at, state)
        HealthMonitor.activity(applicationContext).record("workout", at, at, if (state == 2) 1.0 else 0.0,
            if (state == 2) info.exerciseInfo?.exerciseType?.name else null)
    }
}
