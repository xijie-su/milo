package com.phoneuse.helper

import com.phoneuse.voice.FRAME
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SpokenTest {
    private val before = com.phoneuse.i18n.Lang.locale.also { com.phoneuse.i18n.Lang.follow(java.util.Locale.SIMPLIFIED_CHINESE) }

    @org.junit.After fun restore() = com.phoneuse.i18n.Lang.follow(before)

    @Test
    fun `the same sentence over and over is noise`() {
        for (t in listOf("我说是什么?我说是什么?我说是什么?", "打开微信。打开微信。打开微信。")) assertEquals(t, null, Spoken.of(t))
        for (t in listOf("快点,快点,快点", "打开微信，打开微信", "我说是什么")) assertTrue(t, Spoken.of(t) is Spoken.Words)
        assertEquals(Spoken.Stop, Spoken.of("停停停"))
    }

    @Test
    fun stopNeedsNoName() {
        for (s in listOf("停", "停下。", "停一下！", "好了停下吧", "行了别弄了", "算了算了", "算了吧", "先别做了", "不用了", "米洛，停", "取消")) assertEquals(s, Spoken.Stop, Spoken.of(s))
        for (s in listOf("停车场在哪", "取消明天的闹钟", "不用微信，用短信发", "算一下三乘五", "暂停音乐", "停止播放视频")) assertTrue(s, Spoken.of(s) is Spoken.Words)
    }

    @Test
    fun nameWakesAndIsTakenOff() {
        for (s in listOf("米洛", "嘿，米洛！", "米罗", "蜜洛。", "Milo", "嗨 Milo", "小飞", "小菲小菲", "晓飞？")) assertEquals(s, Spoken.Wake, Spoken.of(s))
        assertEquals(Spoken.Words("打开微信", true), Spoken.of("米洛，打开微信。"))
        assertEquals(Spoken.Words("打开微信", false), Spoken.of("打开微信。"))
        assertEquals(Spoken.Words("消费记录给我看看", false), Spoken.of("消费记录给我看看"))
    }

    @Test
    fun restAndClose() {
        for (s in listOf("退下吧", "你休息吧", "米洛，退下", "再见", "没事了")) assertEquals(s, Spoken.Rest, Spoken.of(s))
        for (s in listOf("关闭助理", "退出语音助理吧", "关掉米洛", "关掉米罗", "关掉小飞")) assertEquals(s, Spoken.Close, Spoken.of(s))
    }

    @Test
    fun inventedSubtitlesAreNothing() {
        for (s in listOf("", "。。。", "嗯", "哈哈哈哈", "嗯，啊。", "请不吝点赞 订阅 转发", "字幕by索兰娅", "谢谢观看", "以下是普通话的句子，用简体中文书写。", "Thank you.")) assertNull(s, Spoken.of(s))
    }

    @Test
    fun correctionsAreRecognised() {
        for (s in listOf("不对，改成3乘5乘9", "再低一点", "点右上角", "顺便把蓝牙关了", "第二个", "不是这个")) assertTrue(s, Spoken.interjects(s))
        for (s in listOf("跟他聊呢", "我会不会", "三未来三天华北地区将迎来降温天气", "你吃饭了没有")) assertFalse(s, Spoken.interjects(s))
    }

    @Test
    fun misheardStopStillStops() {
        for (s in listOf("秦夏", "听下", "挺下。", "听一下")) assertTrue(s, Spoken.soundsLikeStop(s))
        for (s in listOf("听", "请进", "听音乐", "停车场", "下雨")) assertFalse(s, Spoken.soundsLikeStop(s))
        for (s in listOf("停下", "停一下", "停停停")) assertTrue(s, Spoken.surelyStop(s))
        for (s in listOf("停", "取消", "停车场在哪", "停止播放")) assertFalse(s, Spoken.surelyStop(s))
    }

    @Test
    fun ownVoiceIsKnown() {
        val said = "现在是下午三点二十分，电量还剩百分之六十八。"
        assertTrue(Spoken.isEcho("现在是下午三点二十分", said))
        assertTrue(Spoken.isEcho("电量还剩百分之68", said))
        assertFalse(Spoken.isEcho("那把蓝牙关了", said))
    }

    @Test
    fun onlyTheStartIsReadAloud() {
        assertEquals("好了，已经打开", Spoken.aloud("好了\n\n已经打开。"))
        val long = "今天邯郸多云，最高八度，最低零下二度，风不大，出门要穿厚外套。" + "明天有小雪，".repeat(20)
        assertEquals("今天邯郸多云，最高八度，最低零下二度，风不大，出门要穿厚外套。", Spoken.aloud(long))
    }

    @Test
    fun endlessSoundIsCutAtPauses() {
        val u = Utterances(pauseMs = 700)
        val f = ByteArray(FRAME * 2)
        val out = mutableListOf<Int>()
        fun feed(ms: Int, db: Float) = repeat(ms / 30) { u.frame(f, db)?.let { p -> out += p.size / 32 } }
        feed(3_000, -60f)
        feed(900, -25f)
        feed(300, -60f) // 句中换气，不算说完
        feed(600, -25f)
        feed(1_500, -60f)
        feed(30, -20f) // 敲一下桌子
        feed(1_500, -60f)
        feed(600, -25f)
        feed(900, -60f)
        assertEquals(2, out.size)
        assertTrue("$out", out[0] in 2_000..2_900)
        assertTrue("$out", out[1] in 900..1_700)
        feed(30_000, -25f)
        assertEquals("说个不停也要交一次", 3, out.size)
    }

    @Test
    fun otherPeopleTalkingIsDropped() {
        val u = Utterances()
        val f = ByteArray(FRAME * 2)
        val out = mutableListOf<Int>()
        fun feed(ms: Int, db: Float) = repeat(ms / 30) { u.frame(f, db)?.let { p -> out += p.size / 32 } }
        feed(1_500, -65f)
        assertFalse(u.headReady())
        feed(900, -25f)
        assertFalse("还听不出喊没喊名字", u.headReady())
        feed(900, -25f)
        assertTrue(u.headReady())
        u.ignore()
        assertFalse(u.talking)
        assertFalse(u.headReady())
        feed(6_000, -25f)
        assertEquals("不是叫它的，说多久都不要", emptyList<Int>(), out)
        // 旁人话音刚落就喊“米洛”，也接得住。
        feed(420, -65f)
        feed(600, -25f)
        assertTrue(u.talking)
        feed(390, -65f)
        assertTrue("喊完停一下就去认名字", u.headReady())
        feed(900, -65f)
        assertEquals(1, out.size)
        assertTrue("$out", out[0] in 600..1_800)
    }
}
