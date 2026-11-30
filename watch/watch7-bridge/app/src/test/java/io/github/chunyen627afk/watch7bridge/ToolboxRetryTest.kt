package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.assertEquals
import org.junit.Test

class ToolboxRetryTest {
    @Test fun repeatedMissingServiceSlowsDownWithoutGivingUp() {
        val retry = ToolboxRetry()
        for (delay in listOf(15, 30, 60, 120, 240, 480, 900, 900)) {
            assertEquals(delay * 1000L, retry.delayMs)
            retry.attempted()
        }
    }

    @Test fun aReplyRestoresTheShortDelayForTheNextOutage() {
        val retry = ToolboxRetry()
        repeat(10) { retry.attempted() }
        retry.reset()
        assertEquals(15_000L, retry.delayMs)
    }
}
