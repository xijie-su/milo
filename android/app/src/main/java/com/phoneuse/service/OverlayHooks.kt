package com.phoneuse.service

/** Implemented by the overlay manager so gestures and screenshots are not blocked or polluted by it. */
interface OverlayHooks {
    suspend fun <T> passThrough(starts: List<Pair<Int, Int>>, block: suspend () -> T): T
    suspend fun <T> hiddenForCapture(block: suspend () -> T): T

    /** The part of the screen that shows the overlay's panel and not the app; null when there is none. */
    suspend fun covered(): android.graphics.Rect? = null

    /** Takes input focus away from the dock so keys and the IME go to the app underneath. */
    suspend fun releaseInputFocus()

    /** How often the user touched the screen outside the overlay; the agent's own gestures do not count. */
    val userTouches: Int get() = 0

    /** Shows where the agent touches: a ripple at ([x], [y]), a trail to ([x2], [y2]) for a swipe. Visual only. */
    fun showTouch(x: Int, y: Int, x2: Int? = null, y2: Int? = null, long: Boolean = false) = Unit
}
