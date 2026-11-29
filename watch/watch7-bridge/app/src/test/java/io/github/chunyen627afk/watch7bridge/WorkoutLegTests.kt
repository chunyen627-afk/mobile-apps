package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WorkoutLegTests {
    @Test fun rejectsDriftSpikesAndStaleFixes() {
        assertNull(workoutLegMeters(5.0, 3.0, 10f))
        assertNull(workoutLegMeters(2.0, 130.0, 5f))
        assertNull(workoutLegMeters(-2.0, 30.0, 5f))
        assertNull(workoutLegMeters(15.0, 30.0, 90f))
    }

    @Test fun acceptsNormalMovementAndStartsANewSegmentAfterSignalLoss() {
        assertEquals(35.0, workoutLegMeters(20.0, 35.0, 7f)!!, 0.0001)
        assertEquals(0.0, workoutLegMeters(95.0, 2400.0, 5f)!!, 0.0001)
    }
}
