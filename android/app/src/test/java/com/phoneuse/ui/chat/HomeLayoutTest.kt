package com.phoneuse.ui.chat

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** 首页在各种屏幕上放不放得下。尺寸是整块屏幕，单位 dp。 */
class HomeLayoutTest {
    private class Screen(val name: String, val w: Int, val h: Int, val status: Int = 32, val nav: Int = 24) {
        /** 底栏 76，输入框连同上下空 76。 */
        val pane get() = (h - nav - 76 - 76).dp
        val width get() = minOf(w, 560).dp
    }

    private val upright = listOf(
        Screen("老小屏 320", 320, 568, 24, 48), Screen("老安卓 360 三键", 360, 640, 24, 48), Screen("常见 360", 360, 780), Screen("常见 393", 393, 852, 40),
        Screen("大屏 412", 412, 915), Screen("Ultra 480", 480, 1040, 40), Screen("Fold 外屏", 425, 623, 38), Screen("Fold 内屏", 608, 860, 38),
        Screen("细长折叠外屏", 344, 882, 36), Screen("小折叠竖屏", 411, 1005, 36), Screen("平板", 800, 1280), Screen("平板横", 1280, 800),
    )
    private val sideways = listOf(Screen("横 360", 780, 360), Screen("横 412", 915, 412), Screen("Fold 外屏横", 623, 425))

    private fun fits(s: Screen, font: Float, cards: Boolean) {
        val face = HomeLayout.place(s.width, s.pane, s.status.dp, font, cards) ?: return
        val at = "${s.name} 字号$font"
        assertTrue("$at 头像太小 ${face.size}", face.size >= 72.dp)
        assertTrue("$at 压到顶栏", face.top >= s.status.dp + 60.dp)
        assertTrue("$at 下面的字放不下", face.bottom + HomeLayout.below(font, cards) <= s.pane + 0.5.dp)
        assertTrue("$at 比屏幕宽", face.size <= s.width)
    }

    @Test fun nothingOverlapsOnAnyScreen() {
        for (s in upright + sideways) for (font in listOf(0.85f, 1f, 1.15f, 1.3f, 1.6f, 2f)) for (cards in listOf(true, false)) fits(s, font, cards)
    }

    @Test fun everyUprightPhoneShowsTheLargeFace() {
        for (s in upright) assertNotNull(s.name, HomeLayout.place(s.width, s.pane, s.status.dp, 1f, true))
    }

    /** 横过来太矮：不硬塞，头像回到顶栏。 */
    @Test fun aPhoneOnItsSideUsesTheSmallFace() {
        for (s in sideways) assertNull(s.name, HomeLayout.place(s.width, s.pane, s.status.dp, 1f, true))
    }

    @Test fun theKeyboardHidesTheFaceOnlyWhenItCoversIt() {
        val face = HomeLayout.Face(150.dp, 100.dp)
        assertEquals(1f, HomeLayout.shown(face, 260.dp))
        assertEquals(1f, HomeLayout.shown(face, 250.dp))
        assertEquals(0f, HomeLayout.shown(face, 230.dp))
        assertEquals(0f, HomeLayout.shown(face, 0.dp))
        var last = 0f
        for (free in 220..260) HomeLayout.shown(face, free.dp).let { assertTrue(it >= last); last = it }
    }
}
