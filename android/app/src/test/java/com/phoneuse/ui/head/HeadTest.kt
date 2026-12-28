package com.phoneuse.ui.head

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteOrder
import kotlin.random.Random

/** 三维头像里不用显卡就能查的部分：口型、动作、转动。 */
class HeadTest {
    /** 语音合成念的一声元音，0.4 秒，24k。 */
    private fun vowel(name: String): ByteArray = javaClass.getResourceAsStream("/head/$name.pcm")!!.use { it.readBytes() }

    private fun mouthOf(pcm: ByteArray): MouthShape {
        MouthTrack.clear()
        MouthTrack.begin("x", 24000)
        pcm.toList().chunked(1920).forEach { MouthTrack.feed("x", it.toByteArray()) }
        assertNull(MouthTrack.at(10.0))
        MouthTrack.started("x", 10.0)
        return MouthTrack.at(10.2)!!
    }

    @Test
    fun openVowelsOpenTheMouthAndRoundOnesRoundIt() {
        val a = mouthOf(vowel("a"))
        val u = mouthOf(vowel("u"))
        assertTrue("$a", a.a > 0.35 && a.a > a.o)
        assertTrue("$u", u.o > 0.4 && u.o > u.a)
        assertEquals(MouthShape.SHUT, MouthTrack.at(12.0))
        MouthTrack.clear()
        assertNull(MouthTrack.at(10.2))
    }

    @Test
    fun silenceKeepsTheMouthShut() = assertEquals(MouthShape.SHUT, mouthOf(ByteArray(24000)))

    @Test
    fun moodsMoveTheFaceSmoothlyAndItComesToRest() {
        val m = HeadMotion(mouth = { null }, random = Random(3))
        var t = 100.0
        var p = m.step(t)
        fun run(s: Double) {
            repeat((s * 30).toInt()) {
                t += 1 / 30.0
                val q = m.step(t)
                for (i in 0 until 6) assertTrue("第 $i 种表情跳了", kotlin.math.abs(q.w[i] - p.w[i]) < 0.35)
                p = q
            }
        }
        m.mood = HeadMood.DONE
        run(1.5)
        assertTrue(p.w[3] > 0.7)
        m.mood = HeadMood.ASLEEP
        run(2.0)
        assertTrue(p.w[6] > 0.95 && m.resting && m.wake == Double.MAX_VALUE)
        m.mood = HeadMood.IDLE
        var rested = 0
        var blinked = false
        repeat(600) {
            t += 1 / 30.0
            p = m.step(t)
            if (m.resting) rested++
            if (p.w[6] > 0.8) blinked = true
        }
        assertTrue("闲着大半时间不用画，实际 $rested/600", rested > 300 && blinked)
        m.speaking = true
        run(0.5)
        assertTrue(!m.resting)
    }

    @Test
    fun everySecretaryHasAHeadOfAtLeast300kTriangles() {
        for (f in File("../../shared/secretaries").listFiles { f -> f.extension == "head" }!!) {
            val m = HeadModel.parse(f.readBytes())
            assertTrue("${f.name} ${m.tris.sum()}", m.tris.sum() >= 300_000)
            val verts = m.points.remaining() / HeadModel.STRIDE
            val i = m.index.asIntBuffer()
            while (i.hasRemaining()) assertTrue(i.get() in 0 until verts)
            // 瞳仁附近得有点：坐标解对了
            val p = m.points.order(ByteOrder.nativeOrder())
            val near = (0 until verts).count { k ->
                val x = p.getShort(k * HeadModel.STRIDE) / m.perPixel - m.eyeL[0]
                val y = p.getShort(k * HeadModel.STRIDE + 2) / m.perPixel - m.eyeL[1]
                x * x + y * y < 400
            }
            assertTrue("${f.name} 左眼附近 $near 个点", near > 200)
        }
    }

    @Test
    fun wordsSetTheTone() {
        assertTrue(HeadMotion.toneOf("音乐关小了，搞定。") > 0.5)
        assertTrue(HeadMotion.toneOf("抱歉，没找到这个文件。") < -0.5)
    }

    @Test
    fun turningRightMovesTheNoseRight() {
        val r = turn(20f, 0f, 0f)
        assertTrue(r[2] > 0.3f) // 鼻尖（朝观众的 z）去了右边
        assertTrue(turn(0f, 10f, 0f)[5] > 0.1f) // 点头：往下
    }
}
