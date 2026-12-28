package com.phoneuse.app

import com.phoneuse.ui.theme.Secretary
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceTonesTest {
    private val nine = listOf("anchor", "bright", "butler", "calm", "deep", "gentle", "story", "warm", "young")

    @Test fun savedChoicesAreReadBack() {
        assertEquals(VoiceTone.Secretary, VoiceTone.parse(""))
        assertEquals(VoiceTone.Secretary, VoiceTone.parse("server:"))
        assertEquals(VoiceTone.Server("calm"), VoiceTone.parse("server:calm"))
        assertEquals(VoiceTone.Phone(VoiceTone.LOW), VoiceTone.parse("phone:low"))
        assertEquals(VoiceTone.Phone(), VoiceTone.parse("phone:"))
        assertEquals(VoiceTone.Phone(name = "zh-cn-x"), VoiceTone.parse("phone:=zh-cn-x"))
        for ((saved, _) in VoiceTones.choices(Secretary.KAIYANG, nine, listOf("a", "b")).drop(1)) assertTrue(saved, VoiceTone.parse(saved) != VoiceTone.Secretary)
    }

    @Test fun voicesComeFromAListOrFromTheRefusal() {
        assertEquals(nine, VoiceTones.fromError("""{"detail":"没有这个嗓音：?；可用：anchor, bright, butler, calm, deep, gentle, story, warm, young"}"""))
        assertEquals(listOf("alloy", "nova"), VoiceTones.fromList("""{"voices":["alloy",{"id":"nova"}]}"""))
        assertEquals(emptyList<String>(), VoiceTones.fromList("<html>"))
        assertEquals(emptyList<String>(), VoiceTones.fromError("not found"))
    }

    @Test fun theSecretaryBringsTheirOwnVoice() {
        assertEquals("calm", VoiceTones.of(Secretary.KAIYANG, nine))
        assertEquals("gentle", VoiceTones.of(Secretary.YAOGUANG, nine))
        assertEquals("nova", VoiceTones.of(Secretary.OSCAR, listOf("nova")))
        assertNull(VoiceTones.of(Secretary.OSCAR, emptyList()))
    }

    @Test fun bothTheServersAndThePhonesVoicesAreOffered() {
        val ids = VoiceTones.choices(Secretary.KAIYANG, nine, listOf("one")).map { it.first }
        assertEquals(listOf(""), ids.take(1))
        assertTrue(ids.containsAll(nine.map { "server:$it" } + listOf("phone:low", "phone:mid", "phone:", "phone:high")))
        assertTrue("a single system voice needs no row of its own", ids.none { it.startsWith("phone:=") })
        assertEquals(2, VoiceTones.choices(Secretary.KAIYANG, emptyList(), listOf("one", "two")).count { it.first.startsWith("phone:=") })
    }

    @Test fun aSpokenChangeIsUnderstood() {
        fun ask(text: String, now: String = "", voices: List<String> = nine) = VoiceTones.asked(text, now, Secretary.KAIYANG, voices)
        assertEquals("server:young", ask("换成年轻男声")!!.first)
        assertEquals("server:gentle", ask("声音换温柔一点的")!!.first)
        assertEquals("server:butler", ask("换个声音", now = "server:story")!!.first)
        assertEquals("server:bright", ask("换成女声", now = "server:gentle")!!.first)
        assertEquals("phone:", ask("换成手机自带的声音")!!.first)
        assertEquals("phone:low", ask("换个低沉的男声", voices = emptyList())!!.first)
        assertEquals("", ask("换回默认的声音", now = "server:deep")!!.first)
        assertNotNull(ask("你有几个声音"))
        assertNull(ask("你有几个声音")!!.first)
    }

    @Test fun otherRequestsAreNotAboutItsVoice() {
        for (text in listOf("把声音调大一点", "换个铃声", "给视频换个配音", "打开设置里的声音", "把音量改成一半", "帮我换个头像", "用微信发个声音", "换一首歌"))
            assertNull(text, VoiceTones.asked(text, "", Secretary.KAIYANG, nine))
    }

    @Test fun longTextIsCutAtSentenceEnds() {
        val text = "第一句话。第二句话！第三句话？" + "长".repeat(30) + "。"
        val parts = ServerSpeech.parts(text, 20)
        assertEquals(text, parts.joinToString(""))
        assertTrue(parts.all { it.length <= 20 })
        assertEquals("第一句话。第二句话！第三句话？", parts.first())
        assertEquals(emptyList<String>(), ServerSpeech.parts(" \n "))
    }

    @Test fun speechGoesOnlyToTheUsersOwnHttpsServer() {
        assertEquals("https://a.example/ai/v1/audio/speech", VoiceTones.speechAddress("https://a.example/ai/v1/").toString())
        assertNull(VoiceTones.speechAddress("http://a.example/v1/"))
        assertNotNull(VoiceTones.speechAddress("http://127.0.0.1:8179/v1/"))
        assertNull(VoiceTones.speechAddress(""))
    }
}
