package io.github.chunyen627afk.watch7bridge

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.location.Location
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.roundToInt

/** Finished routes are removed only after the phone confirms durable receipt of the last page. */
internal class WorkoutRoutes(context: Context, databaseName: String) : SQLiteOpenHelper(context, databaseName, null, 1) {
    companion object {
        const val PAGE = 32
        val kinds = listOf("步行", "跑步", "騎自行車", "健行", "騎機車", "其他")
        @Volatile private var singleton: WorkoutRoutes? = null
        fun get(context: Context): WorkoutRoutes = singleton ?: synchronized(this) {
            singleton ?: WorkoutRoutes(context.applicationContext, "workout_routes.db").also {
                it.writableDatabase.execSQL("UPDATE routes SET ended=coalesce((SELECT max(t) FROM fixes WHERE route=routes.id), started), interrupted=1 WHERE ended IS NULL")
                singleton = it
            }
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE routes(id TEXT PRIMARY KEY, kind TEXT NOT NULL, started INTEGER NOT NULL, ended INTEGER, interrupted INTEGER DEFAULT 0, sent INTEGER DEFAULT 0, n INTEGER DEFAULT 0, meters REAL DEFAULT 0)")
        db.execSQL("CREATE TABLE fixes(route TEXT, seq INTEGER, t INTEGER, lat INTEGER, lon INTEGER, PRIMARY KEY(route,seq))")
    }
    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit

    data class Current(val id: String, val kind: String, val start: Long, val count: Int, val meters: Double)
    fun active(): Current? = readableDatabase.rawQuery("SELECT id,kind,started,n,meters FROM routes WHERE ended IS NULL LIMIT 1", null).use {
        if (!it.moveToFirst()) null else Current(it.getString(0), it.getString(1), it.getLong(2), it.getInt(3), it.getDouble(4))
    }
    fun start(kind: String): Current {
        active()?.let { return it }
        val now = System.currentTimeMillis()
        val id = UUID.randomUUID().toString()
        writableDatabase.execSQL("INSERT INTO routes(id,kind,started) VALUES(?,?,?)", arrayOf<Any>(id,kind,now))
        return Current(id,kind,now,0,0.0)
    }
    fun add(fix: Location) {
        val current = active() ?: return
        if (!fix.hasAccuracy() || fix.accuracy !in 0f..40f || fix.time < current.start ||
            fix.time > System.currentTimeMillis()+5000 || !fix.latitude.isFinite() || !fix.longitude.isFinite()) return
        var distance = 0.0
        readableDatabase.rawQuery("SELECT t,lat,lon FROM fixes WHERE route=? ORDER BY seq DESC LIMIT 1", arrayOf(current.id)).use {
            if (it.moveToFirst()) {
                val dt = (fix.time - it.getLong(0)) / 1000.0
                val meters = FloatArray(1)
                Location.distanceBetween(it.getInt(1)/1e7, it.getInt(2)/1e7, fix.latitude, fix.longitude, meters)
                distance = workoutLegMeters(dt, meters[0].toDouble(), fix.accuracy) ?: return
            }
        }
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.execSQL("INSERT INTO fixes VALUES(?,?,?,?,?)", arrayOf<Any>(current.id,current.count,fix.time,
                (fix.latitude*1e7).roundToInt(),(fix.longitude*1e7).roundToInt()))
            db.execSQL("UPDATE routes SET n=n+1,meters=meters+? WHERE id=?", arrayOf<Any>(distance,current.id))
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun finish(interrupted: Boolean) {
        writableDatabase.execSQL("UPDATE routes SET ended=max(started,?,coalesce((SELECT max(t) FROM fixes WHERE route=routes.id),0)),interrupted=? WHERE ended IS NULL",
            arrayOf(System.currentTimeMillis(),if (interrupted) 1 else 0))
    }
    fun page(): JSONObject? = readableDatabase.rawQuery("SELECT id,kind,started,ended,interrupted,sent,n,meters FROM routes WHERE ended IS NOT NULL ORDER BY started LIMIT 1", null).use { r ->
        if (!r.moveToFirst()) return null
        val id = r.getString(0)
        val offset = r.getInt(5)
        val samples = JSONArray()
        readableDatabase.rawQuery("SELECT t,lat,lon FROM fixes WHERE route=? AND seq>=? ORDER BY seq LIMIT $PAGE",
            arrayOf(id,offset.toString())).use { p ->
            while (p.moveToNext()) samples.put(JSONArray().put(p.getLong(0)).put(p.getInt(1)).put(p.getInt(2)))
        }
        JSONObject().put("t","workout_route").put("id",id).put("kind",r.getString(1)).put("start",r.getLong(2))
            .put("end",r.getLong(3)).put("interrupted",r.getInt(4)!=0).put("offset",offset).put("total",r.getInt(6))
            .put("meters",r.getDouble(7)).put("points",samples)
    }
    fun acknowledge(ack: JSONObject): Boolean {
        val page = page() ?: return false
        val id = page.getString("id")
        val offset = page.getInt("offset")
        val next = offset + page.getJSONArray("points").length()
        if (ack.optString("id") != id || ack.optInt("offset",-1) != offset || ack.optInt("next",-1) != next) return false
        val db = writableDatabase
        db.beginTransaction()
        try {
            if (next == page.getInt("total")) {
                db.delete("fixes","route=?",arrayOf(id))
                db.delete("routes","id=?",arrayOf(id))
            } else db.execSQL("UPDATE routes SET sent=? WHERE id=?", arrayOf<Any>(next,id))
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
        return true
    }
}


/** A long outage starts a fresh segment without crediting unobserved distance. */
internal fun workoutLegMeters(seconds: Double, meters: Double, accuracy: Float): Double? = when {
    seconds <= 0 || !meters.isFinite() || accuracy !in 0f..40f -> null
    seconds > 90 -> 0.0
    meters < accuracy.coerceIn(4f,15f) || meters / seconds > 60 -> null
    else -> meters
}
