package com.phoneuse.screen

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PictureLookTest {
    private val w = 288
    private val h = 204
    private fun table(vararg white: Bounds): PictureLook {
        val p = IntArray(w * h) { 0xFF165F48.toInt() }
        for (b in white) for (y in b.top until b.bottom) for (x in b.left until b.right) p[y * w + x] = 0xFFFCFCF8.toInt()
        return PictureLook.of(w, h, p)
    }
    private val hand = Bounds(30, 160, 250, 196)

    @Test fun aRaisedCardIsAChangeAndATickingClockIsNot() {
        val before = table(hand)
        assertTrue(before.same(table(hand)))
        assertTrue("a second digit", before.same(table(hand, Bounds(140, 120, 146, 128))))
        assertFalse("a card raised by a seventh of its height", before.same(table(hand, Bounds(60, 154, 84, 160))))
    }

    @Test fun onlyThePlaceOfTheButtonIsCompared() {
        val button = Bounds(170, 138, 200, 150)
        val mine = table(hand, button)
        assertTrue(mine.sameAt(table(button, Bounds(100, 40, 180, 80)), 185.0 / w, 144.0 / h))
        assertFalse(mine.sameAt(table(hand), 185.0 / w, 144.0 / h))
    }

    // The status pill grows and shrinks with its text; that is not the game moving.
    @Test fun whatTheDockCoversIsNotCompared() {
        val dock = Bounds(90, 180, 200, 200)
        val p = IntArray(w * h) { 0xFF165F48.toInt() }
        val without = PictureLook.of(w, h, p)
        for (y in dock.top until dock.bottom) for (x in dock.left until dock.right) p[y * w + x] = 0xFFFFFFFF.toInt()
        assertFalse(without.same(PictureLook.of(w, h, p)))
        assertTrue(without.same(PictureLook.of(w, h, p, dock)))
        assertTrue(PictureLook.of(w, h, p, dock).same(without))
        for (y in 20 until 60) for (x in 40 until 120) p[y * w + x] = 0xFFFFFFFF.toInt()
        assertFalse("the rest still counts", without.same(PictureLook.of(w, h, p, dock)))
    }

    @Test fun aTurnedScreenIsAnotherPicture() {
        val turned = PictureLook.of(h, w, IntArray(w * h) { 0xFF165F48.toInt() })
        assertFalse(table().same(turned))
        assertFalse(table().sameAt(turned, 0.5, 0.5))
        assertEquals(48, turned.columns)
    }
}
