package io.github.chunyen627afk.watch7bridge

import android.app.Instrumentation
import android.location.Location
import org.json.JSONObject
import java.util.UUID

fun Instrumentation.checkWorkoutTransfer() {
    val name = "smoke-" + UUID.randomUUID() + ".db"
    val db = WorkoutRoutes(targetContext, name)
    try {
        val route = db.start("步行")
        val start = route.start - 180_000
        db.writableDatabase.execSQL("UPDATE routes SET started=? WHERE id=?", arrayOf<Any>(start, route.id))
        for (i in 0..32) {
            db.add(Location("test").apply {
                time = start + i * 5_000L
                latitude = 1.0
                longitude = 1.0 + i * 0.0001
                accuracy = 5f
            })
        }
        check(db.active()?.count == 33 && db.page() == null)
        db.finish(false)
        val first = checkNotNull(db.page())
        check(first.getJSONArray("points").length() == 32 && first.getDouble("meters") in 340.0..370.0)
        fun ack(offset: Int, next: Int) = JSONObject().put("id",route.id).put("offset",offset).put("next",next)
        check(!db.acknowledge(ack(0,33)))
        check(db.page()?.toString() == first.toString())
        check(db.acknowledge(ack(0,32)))
        check(!db.acknowledge(ack(0,32)))
        check(db.page()?.getJSONArray("points")?.length() == 1)
        check(db.acknowledge(ack(32,33)) && db.page() == null)
    } finally {
        db.close()
        targetContext.deleteDatabase(name)
    }
}
