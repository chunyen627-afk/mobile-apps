package io.github.chunyen627afk.watch7bridge.ancs

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AncsTest {
    private fun bytes(vararg v: Int) = ByteArray(v.size) { v[it].toByte() }

    private fun attr(id: Int, text: String): ByteArray {
        val d = text.toByteArray(Charsets.UTF_8)
        return bytes(id, d.size and 0xFF, d.size shr 8) + d
    }

    private fun response(uid: Int): ByteArray =
        bytes(0, uid, 0, 0, 0) +
            attr(0, "jp.naver.line") + attr(1, "小明") + attr(2, "") +
            attr(3, "晚上吃什麼？") + attr(5, "20261128T183000") +
            attr(6, "") + attr(7, "清除")

    @Test fun parsesEvent() {
        val e = Ancs.parseEvent(bytes(0, 0x18, 1, 1, 0x78, 0x56, 0x34, 0x12))!!
        assertEquals(Ancs.EVENT_ADDED, e.eventId)
        assertEquals(Ancs.CATEGORY_INCOMING_CALL, e.category)
        assertEquals(0x12345678L, e.uid)
        assertTrue(e.hasPositive)
        assertTrue(e.hasNegative)
        assertFalse(e.silent)
        assertFalse(e.preExisting)
    }

    @Test fun rejectsShortEvent() {
        assertNull(Ancs.parseEvent(bytes(0, 0, 0)))
    }

    @Test fun uidAboveSignedIntRange() {
        val e = Ancs.parseEvent(bytes(2, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF))!!
        assertEquals(0xFFFFFFFFL, e.uid)
    }

    @Test fun buildsGetAttributes() {
        val cmd = Ancs.buildGetAttributes(0x01020304L, maxLen = 256)
        assertArrayEquals(
            bytes(0, 4, 3, 2, 1, 0, 1, 0, 1, 2, 0, 1, 3, 0, 1, 5, 6, 7),
            cmd,
        )
    }

    @Test fun buildsPerformAction() {
        assertArrayEquals(bytes(2, 9, 0, 0, 0, 0), Ancs.buildPerformAction(9, positive = true))
        assertArrayEquals(bytes(2, 9, 0, 0, 0, 1), Ancs.buildPerformAction(9, positive = false))
    }

    @Test fun assemblesSinglePacket() {
        val a = AttributeAssembler().feed(response(7))!!
        assertEquals(7L, a.uid)
        assertEquals("jp.naver.line", a.appId)
        assertEquals("小明", a.title)
        assertEquals("晚上吃什麼？", a.message)
        assertEquals("清除", a.negativeLabel)
        assertEquals("", a.positiveLabel)
    }

    @Test fun assemblesAcrossFragmentsEvenInsideMultibyteText() {
        val full = response(7)
        val asm = AttributeAssembler()
        var result: AncsAttributes? = null
        // 每 5 個位元組切一段，一定會切在中文字的中間
        full.toList().chunked(5).forEach { part ->
            assertNull("不應該提早完成", result)
            result = asm.feed(part.toByteArray())
        }
        assertNotNull(result)
        assertEquals("晚上吃什麼？", result!!.message)
    }

    @Test fun handlesTwoResponsesBackToBack() {
        val asm = AttributeAssembler()
        val first = asm.feed(response(1) + response(2).copyOfRange(0, 4))
        assertEquals(1L, first!!.uid)
        val second = asm.feed(response(2).copyOfRange(4, response(2).size))
        assertEquals(2L, second!!.uid)
    }

    @Test fun dropsUnexpectedCommand() {
        val asm = AttributeAssembler()
        assertNull(asm.feed(bytes(1, 0, 0, 0, 0, 0, 0)))
        assertEquals(3L, asm.feed(response(3))!!.uid)
    }

    @Test fun framingMatchesPhoneSide() {
        assertArrayEquals(bytes(3, 1, 2, 3), Framing.split(bytes(1, 2, 3), 20).single())
        assertArrayEquals(bytes(3), Framing.split(ByteArray(0), 20).single())
        val message = ByteArray(1000) { (it % 251).toByte() }
        val chunks = Framing.split(message, 20)
        assertTrue(chunks.all { it.size <= 20 })
        val r = Reassembler()
        var result: ByteArray? = null
        for (c in chunks) result = r.feed(c)
        assertArrayEquals(message, result)
    }

    @Test fun reassemblerIgnoresChunkWithoutStart() {
        val r = Reassembler()
        assertNull(r.feed(bytes(Framing.FLAG_END, 9)))
        assertArrayEquals(bytes(7), r.feed(bytes(3, 7)))
    }

    @Test fun stepMathAndStatusMessage() {
        val math = io.github.chunyen627afk.watch7bridge.StepMath
        assertEquals(1500, math.todaySteps(total = 11500, base = 10000, carried = 0))
        assertEquals(2300, math.todaySteps(total = 300, base = 0, carried = 2000))
        assertEquals(0, math.todaySteps(total = 5, base = 10, carried = 0))
        assertEquals(
            "{\"t\":\"status\",\"battery\":81,\"charging\":true,\"steps\":4321,\"atMs\":7}",
            math.statusJson(81, true, 4321, 7),
        )
    }

    @Test fun remoteDescriptorIsClosed() {
        val r = io.github.chunyen627afk.watch7bridge.RemoteReports
        assertEquals(1, r.DESCRIPTOR.count { it == 0xC0.toByte() })
        assertEquals(0xC0.toByte(), r.DESCRIPTOR.last())
        assertEquals(1, r.KEY_VOLUME_UP)
    }

    @Test fun sketchLayoutKeepsRouteInsideTheView() {
        val points = intArrayOf(0, 0, 0, 40, 30, 40, 30, 90)
        val layout = io.github.chunyen627afk.watch7bridge.SketchLayout.fit(points, 200f, 160f, 10f)
        for (i in 0 until points.size / 2) {
            val x = layout.x(points[i * 2])
            val y = layout.y(points[i * 2 + 1])
            assertTrue("x=$x", x >= 9.9f && x <= 190.1f)
            assertTrue("y=$y", y >= 9.9f && y <= 150.1f)
        }
        // 往上走的點要畫在比較上面（y 較小），往右的點 x 較大
        assertTrue(layout.y(40) < layout.y(0))
        assertTrue(layout.x(30) > layout.x(0))
    }

    @Test fun voiceCommands() {
        val v = io.github.chunyen627afk.watch7bridge.VoiceCommand
        assertEquals("台北車站", v.destination("導航到台北車站。"))
        assertEquals("板橋大遠百", v.destination("帶我去板橋大遠百"))
        assertEquals("到達旅店", v.destination("導航到到達旅店"))
        assertEquals("去", v.destination("去"))
        assertEquals("最近的加油站", v.destination("幫我找最近的加油站"))
        assertEquals("附近的餐廳", v.destination("找附近的餐廳"))
        assertEquals("{\"t\":\"navigate\",\"q\":\"台北101\",\"mode\":\"scooter\"}", v.toMessage("我要去台北101"))
        assertEquals("{\"t\":\"navigate_stop\"}", v.toMessage("幫我結束導航"))
        assertNull(v.toMessage("  "))
        assertTrue(v.toMessage("到 \"A\" 店")!!.contains("\\\"A\\\""))
    }

    @Test fun amsRoundTrip() {
        assertArrayEquals(bytes(2, 0, 2), Ams.buildSubscribe(Ams.ENTITY_TRACK, Ams.TRACK_ARTIST, Ams.TRACK_TITLE))
        val u = Ams.parseUpdate(bytes(2, 2, 0) + "歌名".toByteArray())!!
        assertEquals(Ams.ENTITY_TRACK, u.entity)
        assertEquals(Ams.TRACK_TITLE, u.attribute)
        assertEquals("歌名", u.value)
        assertTrue(Ams.isPlaying("1,1.0,12.5"))
        assertFalse(Ams.isPlaying("0,0.0,12.5"))
        assertFalse(Ams.isPlaying(""))
    }

    @Test
    fun placeChoices() {
        assertEquals("850 公尺", io.github.chunyen627afk.watch7bridge.PlaceList.distance(850))
        assertEquals("3.2 公里", io.github.chunyen627afk.watch7bridge.PlaceList.distance(3200))
        assertEquals("152 公里", io.github.chunyen627afk.watch7bridge.PlaceList.distance(152000))
        assertEquals("", io.github.chunyen627afk.watch7bridge.PlaceList.distance(-1))
        val place = io.github.chunyen627afk.watch7bridge.PlaceList.Place("工研院", "310台灣新竹縣竹東鎮中興路四段195號", 3200)
        assertEquals("3.2 公里 · 新竹縣竹東鎮中興路四段195號", io.github.chunyen627afk.watch7bridge.PlaceList.subtitle(place))
        assertEquals("8.5 公里 · 新竹市東區光復路二段321號", io.github.chunyen627afk.watch7bridge.PlaceList.subtitle(place.copy(detail = "300台灣新竹市東區光復路二段321號", meters = 8540)))
        assertEquals("420 公尺", io.github.chunyen627afk.watch7bridge.PlaceList.subtitle(place.copy(detail = "", meters = 420)))
    }

    @Test
    fun healthBuffer() {
        val b = io.github.chunyen627afk.watch7bridge.HealthBuffer()
        val t0 = 1_800_000_000_000L - 1_800_000_000_000L % 600_000L
        b.addHeartRate(t0 + 1_000, 60)
        b.addHeartRate(t0 + 2_000, 70)
        b.addHeartRate(t0 + 3_000, 300) // 不合理的讀數不要
        b.addHeartRate(t0 + 600_000, 80) // 下一格
        b.addState(t0, 1)
        b.addState(t0 + 5_000, 1) // 狀態沒變，不重複記
        b.addState(t0 + 60_000, 0)
        val k = t0 / 600_000L
        // 還在累積中的那一格不送
        assertEquals("{\"t\":\"health\",\"hr\":[[$k,65,60,70,2]],\"sl\":[[${t0 / 1000},1],[${t0 / 1000 + 60},0]]}",
            b.nextMessage(t0 + 600_000 + 5_000))
        val again = io.github.chunyen627afk.watch7bridge.HealthBuffer.parse(b.serialize())
        assertEquals(b.nextMessage(t0 + 1_300_000), again.nextMessage(t0 + 1_300_000))
        // 確認後刪除；下一格還沒結束所以沒有下一批
        assertFalse(b.acknowledge(k, t0 / 1000 + 60, t0 + 600_000 + 5_000))
        assertNull(b.nextMessage(t0 + 600_000 + 5_000))
        assertEquals("{\"t\":\"health\",\"hr\":[[${k + 1},80,80,80,1]],\"sl\":[]}", b.nextMessage(t0 + 1_300_000))
    }
}
