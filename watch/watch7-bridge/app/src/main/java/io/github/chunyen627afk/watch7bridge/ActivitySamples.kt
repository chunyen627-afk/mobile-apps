package io.github.chunyen627afk.watch7bridge

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Daily totals replace older totals. A delayed acknowledgement can only remove its own revision. */
internal class ActivitySamples(ctx: Context) {
    private val prefs = ctx.getSharedPreferences("pending_activity", Context.MODE_PRIVATE)

    @Synchronized
    fun record(kind: String, start: Long, time: Long, value: Double, label: String? = null) {
        if (start <= 0 || time < start || !value.isFinite() || value < 0) return
        val key = "$kind:$start"
        val old = prefs.getString(key, null)?.let(::JSONObject)
        if (old != null && (old.getLong("time") > time ||
                (old.getLong("time") == time && old.getDouble("value") == value && old.optString("label") == label.orEmpty()))) return
        val sample = JSONObject().put("kind", kind).put("start", start).put("time", time)
            .put("value", value).put("revision", UUID.randomUUID().toString())
        if (label != null) sample.put("label", label)
        val edit = prefs.edit().putString(key, sample.toString())
        val cutoff = System.currentTimeMillis() - 7 * 86_400_000L
        for (other in prefs.all.keys) {
            if ((other.substringAfter(':').toLongOrNull() ?: 0) < cutoff) edit.remove(other)
        }
        edit.apply()
    }

    @Synchronized
    fun batch(): JSONArray {
        val samples = prefs.all.values.filterIsInstance<String>().map(::JSONObject)
            .sortedBy { it.getLong("time") }.take(16)
        return JSONArray(samples)
    }

    @Synchronized
    fun acknowledge(revisions: JSONArray?) {
        if (revisions == null || revisions.length() !in 1..16) return
        val ids = (0 until revisions.length()).map { revisions.optString(it) }.toSet()
        val edit = prefs.edit()
        for ((key, raw) in prefs.all) {
            if (raw is String && JSONObject(raw).getString("revision") in ids) edit.remove(key)
        }
        edit.apply()
    }
}
