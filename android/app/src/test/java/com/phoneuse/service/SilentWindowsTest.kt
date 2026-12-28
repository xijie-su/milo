package com.phoneuse.service

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SilentWindowsTest {
    private var now = 0L
    private val w = SilentWindows { now }

    @Test
    fun aGameIsAskedOnceThenOnlyNowAndThen() {
        w.opened(7, "com.netease.my")
        w.asked(7, tookMs = 5_003, answered = false)
        assertTrue(w.isSilent(7))
        assertEquals("com.netease.my", w.packageOf(7))
        assertFalse("刚问过", w.askAgain(7))
        now += 10_000
        assertTrue(w.askAgain(7))
        assertFalse("正在问，不重复问", w.askAgain(7))
        w.asked(7, tookMs = 5_000, answered = false)
        assertTrue(w.isSilent(7))
        now += 10_000
        assertTrue(w.askAgain(7))
        w.asked(7, tookMs = 20, answered = true)
        assertFalse("肯回应了就恢复", w.isSilent(7))
    }

    @Test
    fun aWindowBeingSwitchedIsNotSilent() {
        w.asked(3, tookMs = 4, answered = false)
        assertFalse(w.isSilent(3))
    }

    @Test
    fun closedWindowsAreForgotten() {
        w.opened(1, "a")
        w.asked(1, tookMs = 5_000, answered = false)
        w.keepOnly(setOf(2))
        assertFalse(w.isSilent(1))
        assertEquals(null, w.packageOf(1))
    }
}
