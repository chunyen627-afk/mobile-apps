package io.github.chunyen627afk.watch7bridge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class PhotoLayoutTest {
    @Test fun nativeClockEncodesTimeFormatGeometryAndArbitrarySrgb() {
        for (rgb in listOf(0, 0xffffff, 0x0000ff, 0xe31339, 0x43a809, 0x634884, 0xbebebe)) {
            val item = PhotoText(.25, .75, .125, rgb, true)
            val layout = PhotoLayout(item, item, item, hour24 = false, seconds = true)
            val wire = layout.nativeClock()
            assertEquals("2120360060", wire.take(10))
            val channels = DoubleArray(3)
            for ((index, alpha) in wire.drop(10).chunked(3).map { it.toInt() / 255.0 }.withIndex()) {
                for (i in channels.indices) {
                    val channel = if ((index and (4 shr i)) != 0) 255 else 0
                    channels[i] = channels[i] * (1 - alpha) + channel * alpha
                }
            }
            for (i in channels.indices) assertTrue(abs(channels[i] - (rgb shr (16-i*8) and 255)) < 1.6)
            assertEquals('0', PhotoLayout(item.copy(visible=false),item,item,true,false).nativeClock()[0])
        }
    }
}
