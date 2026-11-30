package io.github.chunyen627afk.watch7bridge

internal data class ChargePoint(val at: Long, val level: Int, val source: Int, val status: Int, val temp: Int?)
internal data class ChargeIssue(val since: Long, val at: Long, val start: Int, val end: Int, val kind: String)

/** Replayed from recorded samples, so service restarts don't reset an observed charging session. */
internal class ChargeTrend {
    private var baseline: ChargePoint? = null
    private var previous: ChargePoint? = null
    private var unpluggedAt: Long? = null
    var issue: ChargeIssue? = null
        private set

    fun accept(point: ChargePoint) {
        val prev = previous
        if (prev != null && (point.at < prev.at || point.at - prev.at > 12 * 60_000L)) reset()
        previous = point
        if (point.source == 0) {
            if (unpluggedAt == null) unpluggedAt = point.at
            return
        }
        if (unpluggedAt?.let { point.at - it >= 120_000L } == true) reset()
        unpluggedAt = null
        if (point.status == 5 || point.level == 100) { reset(); return }
        val active = issue
        if (active != null) {
            if (point.level >= active.end + 2) { reset(); baseline = point }
            return
        }
        val start = baseline
        if (start == null || point.level > start.level) { baseline = point; return }
        val minutes = (point.at - start.at) / 60_000L
        val kind = when {
            minutes >= 5 && start.level - point.level >= 2 -> "falling"
            minutes >= 15 && point.level < 95 &&
                !(point.status == 4 && point.level in setOf(80, 85)) -> "flat"
            else -> return
        }
        issue = ChargeIssue(start.at, point.at, start.level, point.level, kind)
    }

    fun current(): ChargeIssue? = if (previous?.source == 0) null else issue
    private fun reset() { baseline = null; issue = null; unpluggedAt = null }
}
