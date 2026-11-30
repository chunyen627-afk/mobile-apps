package io.github.chunyen627afk.watch7bridge

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.net.LocalServerSocket
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject

internal class ChargingJournal(private val ctx: Context) {
    private val db = object : SQLiteOpenHelper(ctx, "charging-journal.db", null, 1) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("CREATE TABLE samples(at INTEGER PRIMARY KEY, level INTEGER NOT NULL, source INTEGER NOT NULL, status INTEGER NOT NULL, temp INTEGER)")
        }
        override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit
    }
    private val handler = Handler(Looper.getMainLooper())
    private val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
    private val trend = ChargeTrend()
    private var last: ChargePoint? = null
    private val instanceId = ctx.getSharedPreferences("charge-diagnostics", Context.MODE_PRIVATE).let { prefs ->
        prefs.getString("instance", null) ?: java.util.UUID.randomUUID().toString().also { prefs.edit().putString("instance",it).apply() }
    }
    @Volatile private var socket: LocalServerSocket? = null
    @Volatile private var report = "{}"
    @Volatile private var stopped = false
    private val tick = Runnable { ctx.registerReceiver(null, filter)?.let(::sample) }
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) { sample(intent) }
    }

    fun start() {
        // Restore from the previous two days; a missed sampling interval starts a fresh baseline.
        val now = System.currentTimeMillis()
        query("at >= ?", arrayOf((now - 2 * DAY).toString()), 10000).forEach { trend.accept(it); last = it }
        ctx.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        ctx.registerReceiver(null, filter)?.let(::sample)
        startSocket()
    }

    private fun sample(intent: Intent) {
        val raw = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        if (scale <= 0 || raw !in 0..scale) return
        val p = ChargePoint(System.currentTimeMillis(), (100L * raw / scale).toInt(),
            intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0), intent.getIntExtra(BatteryManager.EXTRA_STATUS, 1),
            intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE).takeIf { it != Int.MIN_VALUE })
        val prev = last
        val elapsed = p.at - (prev?.at ?: 0)
        val changed = prev == null || prev.source != p.source || prev.status != p.status || elapsed < 0
        val due = p.source != 0 && (elapsed >= PERIOD || (prev?.level != p.level && elapsed >= 60_000))
        if (changed || due) {
            val values = ContentValues().apply {
                put("at",p.at); put("level",p.level); put("source",p.source); put("status",p.status); put("temp",p.temp)
            }
            db.writableDatabase.insertWithOnConflict("samples",null,values,SQLiteDatabase.CONFLICT_REPLACE)
            db.writableDatabase.delete("samples","at < ?",arrayOf((p.at-7*DAY).toString()))
            trend.accept(p)
            last = p
        }
        report = JSONObject().put("version",1).put("instance",instanceId).put("at",p.at).put("level",p.level).put("source",p.source)
            .put("status",p.status).apply {
                p.temp?.let { put("temp",it) }
                trend.current()?.let { put("issue",JSONObject().put("id",it.at).put("since",it.since)
                    .put("start",it.start).put("end",it.end).put("kind",it.kind)) }
            }.toString()
        handler.removeCallbacks(tick)
        if (p.source != 0) handler.postDelayed(tick,(PERIOD - (p.at - (last?.at ?: p.at))).coerceIn(1000L, PERIOD))
    }

    private fun query(where: String, args: Array<String>, limit: Int): List<ChargePoint> {
        return db.readableDatabase.query("samples",arrayOf("at","level","source","status","temp"),
            where,args,null,null,"at ASC",limit.toString()).use { cursor ->
            buildList { while (cursor.moveToNext()) add(ChargePoint(cursor.getLong(0),cursor.getInt(1),
                cursor.getInt(2),cursor.getInt(3),if (cursor.isNull(4)) null else cursor.getInt(4))) }
        }
    }

    fun page(after: Long, through: Long, request: String): JSONObject {
        val rows=query("at > ? AND at <= ?",arrayOf(after.toString(),through.toString()),41)
        val items=JSONArray()
        for (p in rows.take(40)) items.put(JSONArray().put(p.at).put(p.level).put(p.source).put(p.status).put(p.temp ?: JSONObject.NULL))
        return JSONObject().put("t","charge_page").put("request",request).put("rows",items).put("more",rows.size>40)
    }

    // ADB forwarding reaches an Android abstract Unix socket as shell/root. No Wi-Fi listener.
    // One read-only snapshot per connection. No command changes the watch or its display.
    private fun startSocket() {
        val server=runCatching { LocalServerSocket("watch7bridge.charge.v1") }.getOrNull() ?: return
        socket=server
        Thread({
            while (!stopped) {
                val client=runCatching { server.accept() }.getOrNull() ?: break
                client.use {
                    runCatching {
                        if (it.peerCredentials.uid in setOf(0,2000)) {
                            it.outputStream.write((report+"\n").toByteArray(Charsets.UTF_8))
                            it.outputStream.flush()
                            it.soTimeout = 1500
                            // Optional history request: a single eight-byte cursor from the trusted host.
                            val after = java.io.DataInputStream(it.inputStream).readLong()
                            if (after >= 0) {
                                val history = page(after, System.currentTimeMillis(),"")
                                it.outputStream.write((history.toString()+"\n").toByteArray(Charsets.UTF_8))
                                it.outputStream.flush()
                            }
                        }
                    }
                }
            }
        },"charging-status").apply { isDaemon=true; start() }
    }
    fun stop() {
        stopped=true
        runCatching { socket?.close() }
        handler.removeCallbacks(tick)
        ctx.unregisterReceiver(receiver)
        db.close()
    }
    private companion object {
        const val PERIOD = 5 * 60_000L
        const val DAY = 86_400_000L
    }
}
