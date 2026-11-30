package io.github.chunyen627afk.watch7bridge

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import android.view.inspector.WindowInspector
import android.widget.TextView
import org.json.JSONObject
import java.util.UUID

/** 測試 APK 才有此入口，傳送模擬的 iPhone 訊息給正式的解碼與畫面處理。 */
class TripSmoke : Instrumentation() {
    private var checkWorkout = false
    private var gallery = false
    private var openMaps = false
    private var hub = false
    private var mapMessages = false
    private var checkLine = false
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        checkWorkout = arguments?.getString("scenario") == "workout"
        openMaps = arguments?.getString("scenario") == "open_maps"
        gallery = arguments?.getString("scenario") == "gallery"
        hub = arguments?.getString("scenario") == "hub"
        mapMessages = arguments?.getString("scenario") == "map_messages"
        checkLine = arguments?.getString("scenario") == "line"
        start()
    }

    private fun checkPhoneMaps(): String {
        val ctx = targetContext
        ctx.startForegroundService(Intent(ctx,BridgeService::class.java))
        repeat(50) { if (BridgeService.instance == null) SystemClock.sleep(100) }
        val bridge = checkNotNull(BridgeService.instance)
        for (mode in listOf("l","d","w")) {
            val route = JSONObject().put("action","navigate").put("mode",mode).put("lat",25.0478).put("lon",121.5170)
            val intent = checkNotNull(bridge.watchMapIntent(route))
            check(intent.dataString == "google.navigation:q=25.0478,121.517&mode=$mode")
            check(intent.resolveActivity(ctx.packageManager)?.packageName == "com.google.android.apps.maps")
            route.put("lat",91)
            check(runCatching { bridge.watchMapIntent(route) }.isFailure)
        }
        val request = UUID.randomUUID().toString()
        val cmd = JSONObject().put("t","open_watch_map").put("action","open")
            .put("atMs",System.currentTimeMillis()).put("request",request)
        runOnMainSync { bridge.onSnapshot(cmd.toString()) }
        val state = ctx.getSharedPreferences("watch-map-command",0)
        repeat(60) {
            if (state.getString("request",null)==request && state.contains("result")) {
                val status=state.getString("result","")
                check(status == "visible" || status == "notification") { "Map launch result $status" }
                return "PASS: Maps $status, 3 coordinate and travel mode intents resolved, invalid latitude rejected, no route launched"
            }
            SystemClock.sleep(100)
        }
        error("No open map result")
    }

    override fun onStart() {
        if (hub) {
            val result = Bundle()
            try {
                targetContext.startForegroundService(Intent(targetContext, BridgeService::class.java))
                repeat(50) { if (BridgeService.instance == null) SystemClock.sleep(100) }
                val bridge = checkNotNull(BridgeService.instance)
                val settings = PhoneAlertSettings(targetContext)
                val original = settings.snapshot()
                fun apply(value: JSONObject) = runOnMainSync {
                    bridge.onSnapshot(JSONObject().put("t","alert_settings").put("request",UUID.randomUUID().toString())
                        .put("action","save").put("settings",value).toString())
                }
                try {
                    val flags = JSONObject().put("enabled",true).put("wake",false).put("vibrate",false).put("details",false)
                    val config = JSONObject().put("line",flags).put("seconds",2)
                    apply(config)
                    check(settings.seconds == 2 && settings.options("line")?.getBoolean("details") == false)
                    apply(JSONObject().put("seconds",17))
                    check(settings.seconds == 2 && settings.options("line") != null)
                    val state = JSONObject(bridge.watchStatusJson()).getString("network")
                    check(state in setOf("wifi","online","offline","unverified"))
                    result.putString("result","PASS: phone rules applied, invalid update rejected atomically, network=$state")
                } finally { apply(original); check(original.toString() == settings.snapshot().toString()) }
                finish(Activity.RESULT_OK,result)
            } catch (error: Throwable) {
                result.putString("error",error.stackTraceToString()); finish(Activity.RESULT_CANCELED,result)
            }
            return
        }
        if (openMaps) {
            val result=Bundle()
            try { result.putString("result",checkPhoneMaps()); finish(Activity.RESULT_OK,result) }
            catch(error: Throwable) { result.putString("error",error.stackTraceToString()); finish(Activity.RESULT_CANCELED,result) }
            return
        }
        if (gallery) {
            val results=Bundle()
            try { checkGallery(); results.putString("result","PASS: 9 profiles, BLE framing, 6 actual artwork previews, fields, photo pixels and smooth flags"); finish(Activity.RESULT_OK,results) }
            catch(error:Throwable){ results.putString("error",error.stackTraceToString()); finish(Activity.RESULT_CANCELED,results) }
            return
        }
        if (mapMessages) {
            val results = Bundle()
            try {
                results.putString("result", checkMapMessages())
                finish(Activity.RESULT_OK, results)
            } catch (error: Throwable) {
                results.putString("error", error.stackTraceToString())
                finish(Activity.RESULT_CANCELED, results)
            }
            return
        }
        if (checkWorkout) {
            val results = Bundle()
            try {
                checkWorkoutTransfer()
                results.putString("result", "PASS: 33 GPS fixes, 2 pages, offline retention, stale ACK rejected, final ACK cleanup")
                finish(Activity.RESULT_OK, results)
            } catch (error: Throwable) {
                results.putString("error", error.stackTraceToString())
                finish(Activity.RESULT_CANCELED, results)
            }
            return
        }
        if (checkLine) {
            val results = Bundle()
            try {
                checkLineNotifications()
                results.putString("result", "PASS: sender, group subtitle fallback, message, removal (notification and app)")
                finish(Activity.RESULT_OK, results)
            } catch (error: Throwable) {
                results.putString("error", error.stackTraceToString())
                finish(Activity.RESULT_CANCELED, results)
            }
            return
        }
        val id = UUID.randomUUID().toString()
        val results = Bundle()
        try {
            targetContext.startForegroundService(Intent(targetContext, BridgeService::class.java))
            repeat(50) { if (BridgeService.instance == null) SystemClock.sleep(100) }
            val service = checkNotNull(BridgeService.instance)
            fun step(state: String, text: String, meters: Int? = null, arrow: String = "") {
                val json = JSONObject().put("t", "navigation").put("trip", id)
                    .put("state", state).put("text", text).put("arrow", arrow).put("meters", meters)
                runOnMainSync { service.onSnapshot(json.toString()) }
                waitForIdleSync()
            }
            fun labels(view: View): List<String> = when (view) {
                is TextView -> listOf(view.text.toString())
                is ViewGroup -> (0 until view.childCount).flatMap { labels(view.getChildAt(it)) }
                else -> emptyList()
            }
            fun displayed(): List<String> {
                var result = emptyList<String>()
                runOnMainSync { result = WindowInspector.getGlobalWindowViews().flatMap { labels(it) } }
                return result
            }
            step("guiding", "右轉", 200, "→")
            check("→  200 公尺" in displayed())
            step("guiding", "右轉", 50, "→")
            check("→  50 公尺" in displayed())
            step("rerouting", "正在重新規劃路線")
            check("正在重新規劃路線" in displayed() && "→  50 公尺" !in displayed())
            step("guiding", "左轉", 80, "←")
            check("←  80 公尺" in displayed())
            step("ended", "導航已結束")
            check("收合" !in displayed())
            results.putString("result", "PASS: open, countdown, reroute, replacement, close")
            finish(Activity.RESULT_OK, results)
        } catch (error: Throwable) {
            runOnMainSync { BridgeService.instance?.tripDisplay?.clear() }
            results.putString("error", error.stackTraceToString())
            finish(Activity.RESULT_CANCELED, results)
        }
    }
}
