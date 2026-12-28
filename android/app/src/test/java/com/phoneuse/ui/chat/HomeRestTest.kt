package com.phoneuse.ui.chat

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeRestTest {
    private val now = 1_800_000_000_000L

    @Test fun anOldTalkRestsAndAFreshOneDoesNot() {
        assertTrue(HomeRest.rested(now - 21 * 60_000L, now))
        assertFalse(HomeRest.rested(now - 19 * 60_000L, now))
        assertFalse(HomeRest.rested(now + 5_000L, now)) // written after the chat was opened
        assertFalse(HomeRest.rested(null, now))
    }

    @Test fun theGreetingFollowsTheClock() {
        assertTrue(HomeText.greeting(8, "안나").startsWith("좋은 아침"))
        assertTrue(HomeText.greeting(23, "안나").startsWith("좋은 저녁"))
        assertTrue(HomeText.greeting(2, "안나").startsWith("좋은 저녁"))
    }
}
