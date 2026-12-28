package com.phoneuse.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PageTurnsTest {
    private val keep = setOf("chat", "routines")

    @Test
    fun `the first page is there at once`() {
        val t = PageTurns<String>().turn("chat", keep)
        assertNull(t.from)
        assertTrue(t.done)
        assertEquals(1f, t.fade.value)
    }

    @Test
    fun `a new page starts unseen over the one it replaces`() {
        val pages = PageTurns<String>()
        pages.turn("chat", keep)
        val t = pages.turn("routines", keep)
        assertEquals("chat", t.from)
        assertFalse(t.done)
        assertEquals(0f, t.fade.value)
        assertEquals(listOf("chat", "routines"), t.alive)
    }

    @Test
    fun `tabs stay and other pages go after the next change`() {
        val pages = PageTurns<String>()
        pages.turn("chat", keep)
        pages.turn("usage", keep)
        assertEquals(listOf("chat", "usage"), pages.turn("chat", keep).alive)
        assertEquals(listOf("chat", "routines"), pages.turn("routines", keep).alive)
        assertEquals(listOf("chat", "routines"), pages.turn("chat", keep).alive)
    }
}
