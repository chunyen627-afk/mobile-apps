package io.github.chunyen627afk.watch7bridge

/** Share one backoff across GATT sessions until the toolbox actually replies. */
internal class ToolboxRetry {
    var delayMs = 15_000L
        private set

    fun attempted() {
        delayMs = (delayMs * 2).coerceAtMost(15 * 60_000L)
    }

    fun reset() {
        delayMs = 15_000L
    }
}
