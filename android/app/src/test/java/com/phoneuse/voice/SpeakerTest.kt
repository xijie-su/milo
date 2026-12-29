package com.phoneuse.voice

import kotlin.math.PI
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SpeakerTest {
    /** 同一段声音，电脑版（numpy）算出来的几个数。 */
    @Test
    fun hearsTheSameAsTheComputer() {
        val pcm = ByteArray(32_000)
        for (i in 0 until 16_000) {
            val t = i / 16_000.0
            val quiet = i in 6_400 until 8_800
            val v = if (quiet) 0 else (6000 * sin(2 * PI * 220 * t) + 3000 * sin(2 * PI * 1310 * t * (1 + t / 4)) + 900 * sin(2 * PI * 3700 * t)).toInt()
            pcm[2 * i] = v.toByte()
            pcm[2 * i + 1] = (v shr 8).toByte()
        }
        val (x, seconds) = Speaker.features(pcm)!!
        assertEquals(0.86f, seconds, 0.001f)
        assertEquals(84 * 80, x.size)
        for ((row, band, want) in listOf(Triple(0, 0, 1.2845f), Triple(0, 7, 0.0368f), Triple(10, 33, 9.6991f), Triple(40, 60, 6.5978f), Triple(60, 79, 0.5783f), Triple(83, 20, -0.3445f))) {
            assertEquals("$row,$band", want, x[row * 80 + band], 0.02f)
        }
        assertNull(Speaker.features(ByteArray(4_000)))
    }

    private fun voice(x: Float, y: Float, seconds: Float = 3f) = VoicePrint(Speaker.unit(floatArrayOf(x, y)), seconds)

    @Test
    fun goesOnOnlyWithWhoeverCalled() {
        val talker = Talker()
        assertTrue(talker.isSame(voice(1f, 0f)))
        talker.learn(voice(1f, 0f), calling = true)
        assertTrue(talker.isSame(voice(0.8f, 0.6f)))
        assertFalse(talker.isSame(voice(0.1f, 1f)))
        assertTrue("听不出来就不拦", talker.isSame(null))
        talker.learn(voice(0.1f, 1f), calling = true)
        assertTrue("换个人喊名字，就听那个人的", talker.isSame(voice(0f, 1f)) && !talker.isSame(voice(1f, -0.1f)))
        talker.forget()
        assertTrue(talker.isSame(voice(1f, 0f)))
    }
}
