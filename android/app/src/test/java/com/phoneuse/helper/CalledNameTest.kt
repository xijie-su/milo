package com.phoneuse.helper

import com.phoneuse.i18n.Lang
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Locale

/** 喊谁的名字谁答应：选的秘书，或用户自己起的名字。和电脑版 tests/test_names.py 同样的话。 */
class CalledNameTest {
    private val before = Lang.locale

    private fun called(name: String, lang: String = "zh") {
        Lang.follow(Locale.forLanguageTag(lang))
        CalledName.source = { name }
    }

    @After fun back() {
        CalledName.source = { "" }
        Lang.follow(before)
    }

    /** 没先告诉名字时，Whisper large-v3-turbo 听六种嗓音喊这些名字写出来的字。 */
    @Test fun aNameIsHeardHoweverItWasWritten() {
        val heard = mapOf(
            "里昂" to listOf("李昂 打开计算器。", "嘿,李昂,打开计算器", "李扬打开计算器,", "嘿 李昂 打开计算器", "李杨。", "梁。", "李奥。"),
            "安娜" to listOf("安娜,打开计算器。"),
            "艾琳" to listOf("爱琳打开计算器。", "爱琳,打开计算器。", "Aline."),
            "伊森" to listOf("E3 打开计算器。", "一森打开计算器。", "依森，打开计算器", "嘿,Eason,打开计算器", "嘿,一森,打开计算器"),
            "芙蕾雅" to listOf("嘿,弗雷亚,打开计算器", "弗雷雅打开计算器。", "弗雷牙打开计算器。", "嘿,弗里亚,打开计算器"),
            "克拉拉" to listOf("嘿,可拉拉,打开计算器", "嗯,克拉拉。", "嘿, 柯拉拉, 打开计算器"),
            "奥斯卡" to listOf("奥斯卡打开计算器。"),
            "菲利克斯" to listOf("菲利克斯打开计算器。", "菲力克斯，打开计算器"),
        )
        for ((name, all) in heard) for (text in all) {
            called(name)
            assertEquals("$name ← $text", if ("计算器" in text) Spoken.Words("打开计算器", named = true) else Spoken.Wake, Spoken.of(text))
        }
    }

    @Test fun everydayWordsDoNotWakeIt() {
        val said = listOf(
            "里昂" to "立案了没有", "里昂" to "离岸账户是什么", "里昂" to "两点提醒我开会", "里昂" to "连接蓝牙", "里昂" to "梁朝伟的电影",
            "安娜" to "按那个红色按钮", "安娜" to "按哪个按钮", "艾琳" to "哎另外帮我看一下", "艾琳" to "爱你",
            "伊森" to "医生说要多喝水", "伊森" to "一声不吭", "伊森" to "一生平安", "芙蕾雅" to "服了呀",
            "里昂" to "昨天里昂来过", "小白" to "小百货在哪里", "贾维斯" to "加尾号",
        )
        for ((name, text) in said) {
            called(name)
            assertFalse("$name ← $text", Spoken.named(text))
        }
    }

    @Test fun otherLanguages() {
        val said = listOf(
            listOf("en", "Leon", "Leon, open the calculator.", "open the calculator"), listOf("en", "Ethan", "Hey Ethen, open the calculator.", "open the calculator"),
            listOf("en", "Clara", "Klara open the calculator", "open the calculator"), listOf("en", "Jarvis", "hey jarvis what time is it", "what time is it"),
            listOf("en", "Mary Ann", "Mary Anne, what time is it", "what time is it"), listOf("zh", "Jarvis", "Jarvis打开计算器", "打开计算器"),
            listOf("ja", "アンナ", "ねえアンナ、電卓を開いて", "電卓を開いて"), listOf("ja", "アンナ", "あんな、電卓を開いて", "電卓を開いて"),
            listOf("ko", "안나", "안나야 계산기 열어 줘", "계산기 열어 줘"), listOf("ko", "레온", "레온아, 계산기 열어 줘", "계산기 열어 줘"),
            listOf("es", "Óscar", "Oye, Oscar, abre la calculadora", "abre la calculadora"), listOf("ru", "Фрейя", "Фрея, открой калькулятор", "открой калькулятор"),
        )
        for ((lang, name, text, request) in said) {
            called(name, lang)
            assertEquals("$name ← $text", Spoken.Words(request, named = true), Spoken.of(text))
        }
        for ((lang, name, text) in listOf(Triple("en", "Leon", "Leonardo painted it"), Triple("en", "Clara", "clear the table"), Triple("ja", "アンナ", "あんなの見たことない"), Triple("ko", "안나", "안나푸르나 등산"))) {
            called(name, lang)
            assertFalse("$name ← $text", Spoken.named(text))
        }
    }

    @Test fun aNewNameCountsAtOnceAndMiloAlwaysDoes() {
        called("里昂")
        assertTrue(Spoken.named("里昂，几点了"))
        called("安娜")
        assertFalse(Spoken.named("里昂，几点了"))
        for (text in listOf("安娜，几点了", "米洛，几点了", "小飞，几点了")) assertTrue(text, Spoken.named(text))
        assertEquals(Spoken.Stop, Spoken.of("安娜，停下"))
        assertEquals(Spoken.Close, Spoken.of("关掉安娜"))
        assertEquals(Spoken.Close, Spoken.of("关掉米洛"))
        called("Leon", "en")
        assertEquals(Spoken.Close, Spoken.of("turn off Leon"))
    }

    @Test fun theNameGoesBeforeLearningWords() {
        called("里昂")
        assertEquals("发日报", Teach.begins("李昂，学习模式，我教你发日报"))
        assertTrue(Teach.ends("里昂，教完了"))
        assertTrue(Teach.drops("里昂，不教了"))
    }

    @Test fun whatTheUserTypedBecomesAName() {
        assertEquals("小 白", CalledName.tidy("  小 白\n"))
        assertEquals("贾维斯", CalledName.tidy("“贾维斯”。"))
        assertEquals("José O'Neil", CalledName.tidy("José O'Neil"))
        assertEquals("", CalledName.tidy("!!!"))
        assertEquals(CalledName.LONGEST, CalledName.tidy("长".repeat(40)).length)
        assertEquals(CalledName.Trouble.SHORT, CalledName.trouble("白"))
        assertEquals(CalledName.Trouble.EVERYDAY, CalledName.trouble("老师"))
        assertNull(CalledName.trouble("里昂"))
        assertNull(CalledName.trouble("Leon"))
    }

    @Test fun speechToTextIsToldTheName() {
        assertEquals("", CalledName.hint())
        called("里昂")
        assertTrue(CalledName.hint().endsWith("书写。里昂。"))
        called("Leon", "en")
        assertEquals("Hey Leon, hello.", CalledName.hint())
    }

    @Test fun theComputerUsesTheSameList() {
        val computer = File("../../mac/src/freefall/names.txt").takeIf { it.exists() } ?: return
        assertTrue(File("src/main/resources/names.txt").readBytes().contentEquals(computer.readBytes()))
    }
}
