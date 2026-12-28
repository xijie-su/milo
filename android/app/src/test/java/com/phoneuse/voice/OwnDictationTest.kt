package com.phoneuse.voice

import java.io.ByteArrayOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OwnDictationTest {
    private fun SpeechGate.hear(db: Float, ms: Int) = repeat(ms / 30) { if (!over) frame(db) }

    @Test fun silenceEndsAfterTheWaitWithNothingHeard() {
        val gate = SpeechGate(waitMs = 3_000, pauseMs = 1_200)
        gate.hear(-62f, 10_000)
        assertFalse(gate.heard)
        assertEquals(3_000, gate.elapsedMs)
    }

    @Test fun aSentenceEndsAfterThePause() {
        val gate = SpeechGate(6_000, 1_200)
        gate.hear(-62f, 900)
        repeat(8) { gate.hear(-28f, 240); gate.hear(-50f, 90) }
        assertTrue(gate.heard)
        assertTrue(gate.voiceStartMs in 600..1_000)
        gate.hear(-62f, 10_000)
        assertTrue(gate.over)
        assertTrue(gate.elapsedMs - gate.voiceEndMs in 1_200..1_260)
    }

    @Test fun speakingAtOnceIsHeard() {
        val gate = SpeechGate(6_000, 1_200)
        gate.hear(-25f, 300)
        assertTrue(gate.heard)
        assertEquals(0, gate.voiceStartMs)
    }

    @Test fun aKnockIsNotAVoiceAndSteadyNoiseEnds() {
        val knock = SpeechGate(3_000, 1_200)
        knock.hear(-60f, 600); knock.hear(-20f, 60); knock.hear(-60f, 9_000)
        assertFalse(knock.heard)
        val fan = SpeechGate(3_000, 1_200)
        fan.hear(-34f, 20_000)
        assertTrue(fan.over)
    }

    @Test fun aFaintVoiceInTheRoomDoesNotKeepItOpen() {
        val gate = SpeechGate(6_000, 2_000)
        gate.hear(-62f, 600)
        repeat(6) { gate.hear(-26f, 240); gate.hear(-40f, 90) }
        val end = gate.voiceEndMs
        repeat(40) { gate.hear(-48f, 240); gate.hear(-62f, 90) }
        assertTrue(gate.over)
        assertTrue("${gate.voiceEndMs} $end", gate.voiceEndMs == end)
    }

    @Test fun onlyTheVoiceIsSent() {
        val gate = SpeechGate(6_000, 1_200)
        val sound = ByteArrayOutputStream()
        gate.hear(-62f, 3_000); gate.hear(-25f, 900); gate.hear(-62f, 1_200)
        sound.write(ByteArray((gate.elapsedMs * 32).toInt()))
        val seconds = clip(sound, gate).size / 32_000f
        assertTrue("$seconds", seconds in 1.2f..1.9f)
        assertEquals(44 + 100, wav(ByteArray(100)).size)
    }

    @Test fun speechGoesWhereTheAiIs() {
        assertEquals("http://127.0.0.1:8178/v1/audio/transcriptions", speechUrl("http://127.0.0.1:18310/v1/"))
        assertEquals("https://ai.example.com/v1/audio/transcriptions", speechUrl("https://ai.example.com/v1/"))
        assertEquals(null, speechUrl(""))
    }

    @Test fun xiaomisMutedServiceIsNotUsed() {
        val own = "com.phoneuse" to "com.phoneuse.assist.StubRecognitionService"
        val xiaomi = "com.xiaomi.mibrain.speech" to "com.xiaomi.mibrain.speech.asr.AsrService"
        val google = "com.google.android.tts" to "x"
        assertEquals(VoiceEngine.Own, pickVoiceEngine(listOf(xiaomi, own), "com.phoneuse", false))
        assertEquals(VoiceEngine.Service("com.google.android.tts", "x"), pickVoiceEngine(listOf(xiaomi, own, google), "com.phoneuse", false))
    }
}
