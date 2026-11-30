package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.*
import org.junit.Test

class ChargeTrendTest {
    private val trend = ChargeTrend()
    private fun point(min: Int, level: Int, source: Int = 4, status: Int = 2) {
        trend.accept(ChargePoint(1000L + min * 60_000L,level,source,status,380))
    }
    @Test fun fallingWhilePlugged() {
        point(0,80); point(4,78); assertNull(trend.current())
        point(5,78); val id=trend.current()!!.at
        assertEquals("falling",trend.current()!!.kind)
        point(10,77); assertEquals(id,trend.current()!!.at)
        point(15,80); assertNull(trend.current())
    }
    @Test fun plateauAndProgress() {
        point(0,37); point(5,38); point(10,38); point(15,38); assertNull(trend.current())
        point(20,38); assertEquals("flat",trend.current()!!.kind)
    }
    @Test fun removalAndMissingMeasurementsStartANewSession() {
        point(0,60); point(5,60); point(9,60,0); point(15,56); assertNull(trend.current())
        point(50,40); assertNull(trend.current())
    }
    @Test fun noWarningsAtFullOrTypicalProtectionPlateau() {
        for (i in 0..4) point(i*5,85,4,4)
        assertNull(trend.current())
        for (i in 5..9) point(i*5,100,4,5)
        assertNull(trend.current())
    }
}
