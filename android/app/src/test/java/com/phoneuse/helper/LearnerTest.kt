package com.phoneuse.helper

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LearnerTest {
    private val before = com.phoneuse.i18n.Lang.locale.also { com.phoneuse.i18n.Lang.follow(java.util.Locale.SIMPLIFIED_CHINESE) }

    @org.junit.After fun restore() = com.phoneuse.i18n.Lang.follow(before)

    private var time = 0L
    private val log = LessonLog { time }

    @Test
    fun writesDownWhatWasDoneInOrder() {
        log.app("com.tencent.mm", "微信")
        log.touched("A")
        time += 100
        log.did("点「我」")
        time += 3_000
        log.said("这里要等它转完")
        log.scrolled()
        log.touched("B")
        time += 4_000
        log.touched("C")
        time += 200
        log.scrolled()
        val sent = log.message("签到", "Z")
        assertEquals(
            """
            用户说要教的是：签到
            经过（图是碰屏幕之前那一刻的画面，对比下一张就知道点了什么）：
            - 到了「微信」
            - 点「我」（图1）
            - 用户说：这里要等它转完
            - 碰了一下屏幕（图2）
            - 滑动（图3）
            - 做完时的画面（图4）
            """.trimIndent(),
            sent.text,
        )
        assertEquals(listOf("A", "B", "C", "Z"), sent.images.map { it.base64 })
        assertEquals(3, log.hands)
        assertEquals(mapOf("com.tencent.mm" to "微信"), log.apps)
    }

    @Test
    fun typingIsOneStepAndSecretsAreNotRead() {
        for (word in listOf("咖", "咖啡", "咖啡豆")) {
            log.touched("K")
            time += 300
            log.typed("搜索", word)
        }
        time += 9_000
        log.typed("密码", "abc")
        time += 9_000
        log.typed("", null)
        val text = log.message("", null).text
        assertTrue("- 在「搜索」里输入「咖啡豆」\n" in text)
        assertFalse("碰了" in text || "abc" in text)
        assertEquals(2, Regex("保密内容").findAll(text).count())
    }

    @Test
    fun aLongGameSendsOnlySomePictures() {
        repeat(300) {
            time += 2_000
            log.touched("$it")
        }
        val sent = log.message("", "end")
        assertTrue(sent.images.size in 10..LessonLog.MAX_SHOTS)
        assertEquals("end", sent.images.last().base64)
    }

    @Test
    fun knowsWhenTeachingBeginsAndEnds() {
        assertEquals("", Teach.begins("学习模式"))
        assertEquals("", Teach.begins("打开学习模式吧"))
        assertEquals("", Teach.begins("你看我做一遍"))
        assertEquals("签到", Teach.begins("我来教你怎么签到"))
        assertEquals("发红包", Teach.begins("看我怎么发红包"))
        for (no in listOf("打开抖音的学习模式", "看看我的微信", "帮我学习英语", "教我做饭")) assertNull(no, Teach.begins(no))
        for (yes in listOf("学完了", "好了，教完了", "你学会了吗", "结束学习模式", "就这样吧", "搞定了")) assertTrue(yes, Teach.ends(yes))
        for (no in listOf("做完这个再点活动", "记住这里要等一下", "点完成")) assertFalse(no, Teach.ends(no))
        for (yes in listOf("算了", "米洛，取消", "不教了")) assertTrue(yes, Teach.drops(yes))
        assertFalse(Teach.drops("取消那个弹窗"))
        assertTrue(Teach.fixes("不对，第二步要点活动"))
        assertFalse(Teach.fixes("打开微信"))
    }
}
