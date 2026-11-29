package io.github.chunyen627afk.watch7bridge

/**
 * 還沒送到 iPhone 的心跳與睡眠資料。純資料處理，可在電腦上測試。
 *
 * 心跳以 10 分鐘為一格，只留平均、最低、最高與筆數；睡眠只記狀態變化的時間點。
 * iPhone 回覆確認後才刪除，沒連上時最多保留 [KEEP_BUCKETS] 格（約 7 天）。
 */
class HealthBuffer {

    class Bucket(var sum: Long, var count: Int, var min: Int, var max: Int)

    /** 10 分鐘格的編號（epoch 毫秒 ÷ 600000）→ 統計。 */
    private val heart = java.util.TreeMap<Long, Bucket>()

    /** 狀態變化：時間（epoch 秒）與狀態（0 醒著、1 睡著、2 運動）。依時間排序。 */
    private val sleep = ArrayList<LongArray>()

    val isEmpty: Boolean get() = heart.isEmpty() && sleep.isEmpty()

    fun addHeartRate(timeMs: Long, bpm: Int) {
        if (bpm < 25 || bpm > 240 || timeMs <= 0) return
        val bucket = heart.getOrPut(timeMs / BUCKET_MS) { Bucket(0, 0, bpm, bpm) }
        bucket.sum += bpm
        bucket.count++
        if (bpm < bucket.min) bucket.min = bpm
        if (bpm > bucket.max) bucket.max = bpm
        while (heart.size > KEEP_BUCKETS) heart.pollFirstEntry()
    }

    /** 只在狀態真的改變時記一筆。 */
    fun addState(timeMs: Long, state: Int) {
        if (state !in 0..2 || timeMs <= 0) return
        val seconds = timeMs / 1000
        val last = sleep.lastOrNull()
        if (last != null && (last[1].toInt() == state || seconds <= last[0])) return
        sleep.add(longArrayOf(seconds, state.toLong()))
        while (sleep.size > KEEP_STATES) sleep.removeAt(0)
    }

    /**
     * 要送給 iPhone 的下一批。還在累積中的那一格（[nowMs] 所在的格）不送。沒有東西可送時回傳 null。
     * 格式：{"t":"health","hr":[[格編號,平均,最低,最高,筆數],…],"sl":[[秒,狀態],…]}
     */
    fun nextMessage(nowMs: Long, limit: Int = BATCH): String? {
        val current = nowMs / BUCKET_MS
        val hr = heart.headMap(current).entries.take(limit)
        val sl = sleep.take(limit)
        if (hr.isEmpty() && sl.isEmpty()) return null
        return buildString {
            append("{\"t\":\"health\",\"hr\":[")
            hr.forEachIndexed { i, (key, b) ->
                if (i > 0) append(',')
                append('[').append(key).append(',').append(Math.round(b.sum.toDouble() / b.count)).append(',')
                    .append(b.min).append(',').append(b.max).append(',').append(b.count).append(']')
            }
            append("],\"sl\":[")
            sl.forEachIndexed { i, e ->
                if (i > 0) append(',')
                append('[').append(e[0]).append(',').append(e[1]).append(']')
            }
            append("]}")
        }
    }

    /** iPhone 確認已存好：心跳到第 [hrTo] 格、睡眠到 [slTo] 秒為止的都可以刪。回傳是否還有東西要送。 */
    fun acknowledge(hrTo: Long, slTo: Long, nowMs: Long): Boolean {
        heart.headMap(hrTo, true).clear()
        sleep.removeAll { it[0] <= slTo }
        return nextMessage(nowMs) != null
    }

    // ---------------------------------------------------------------- 存檔（每行一筆）

    fun serialize(): String = buildString {
        for ((key, b) in heart) append("h,").append(key).append(',').append(b.sum).append(',').append(b.count)
            .append(',').append(b.min).append(',').append(b.max).append('\n')
        for (e in sleep) append("s,").append(e[0]).append(',').append(e[1]).append('\n')
    }

    companion object {
        const val BUCKET_MS = 600_000L
        private const val KEEP_BUCKETS = 7 * 144
        private const val KEEP_STATES = 400
        private const val BATCH = 60

        fun parse(text: String): HealthBuffer {
            val buffer = HealthBuffer()
            for (line in text.lineSequence()) {
                val p = line.split(',')
                try {
                    when {
                        p.size == 6 && p[0] == "h" ->
                            buffer.heart[p[1].toLong()] = Bucket(p[2].toLong(), p[3].toInt(), p[4].toInt(), p[5].toInt())
                        p.size == 3 && p[0] == "s" -> buffer.sleep.add(longArrayOf(p[1].toLong(), p[2].toLong()))
                    }
                } catch (_: NumberFormatException) { }
            }
            buffer.heart.entries.removeAll { it.value.count <= 0 }
            return buffer
        }
    }
}
