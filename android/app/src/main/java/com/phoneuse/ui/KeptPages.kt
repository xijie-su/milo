package com.phoneuse.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.zIndex
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.rememberLifecycleOwner

/** Whether the page this is on can be seen: what moves by itself stops while it cannot. */
val LocalPageSeen = compositionLocalOf { true }

/**
 * The pages behind the tabs. A page in [keep] that was opened once stays as it is while another one is in front, so
 * coming back shows it at once: building it again made the portrait, the light and the cards appear one after
 * another, which looked like flicker. The page that comes to the front fades in over the one it replaces, which
 * stays solid below it until then, so nothing dims in between.
 *
 * A page out of sight is not placed: it is not drawn, takes no touches and is not read out. Its lifecycle stops too,
 * which ends dictation there and takes its back handlers away.
 */
@Composable
internal fun <T : Any> KeptPages(current: T, keep: Set<T>, background: Color, modifier: Modifier = Modifier, page: @Composable (T) -> Unit) {
    val pages = remember { PageTurns<T>() }
    val turn = remember(current) { pages.turn(current, keep) }
    val focus = LocalFocusManager.current
    val around = LocalPageSeen.current
    LaunchedEffect(turn) {
        if (turn.from == null) return@LaunchedEffect
        focus.clearFocus()
        turn.fade.animateTo(1f, tween(FADE_MS))
        turn.done = true
    }
    Box(modifier.fillMaxSize()) {
        for (p in turn.alive) key(p) {
            val front = p == current
            val seen = front || (p == turn.from && !turn.done)
            // One that is not kept goes once it is covered.
            if (seen || p in keep) {
                val room = remember { arrayOf<Constraints?>(null) }
                val owner = rememberLifecycleOwner(if (front) Lifecycle.State.RESUMED else Lifecycle.State.CREATED)
                CompositionLocalProvider(LocalLifecycleOwner provides owner, LocalPageSeen provides (seen && around)) {
                    Box(
                        Modifier
                            .fillMaxSize()
                            .zIndex(if (front) 1f else 0f)
                            .layout { content, limits ->
                                // Behind the front page it keeps the room it had: the tab bar's place would push a list that is scrolled down.
                                val own = if (front) limits.also { room[0] = it } else room[0] ?: limits
                                val placed = content.measure(own)
                                layout(limits.constrainWidth(placed.width), limits.constrainHeight(placed.height)) { if (seen) placed.placeWithLayer(0, 0) { alpha = if (front) turn.fade.value else 1f } }
                            }
                            .background(background),
                    ) { page(p) }
                }
            }
        }
    }
}

internal const val FADE_MS = 140

/** One change of page: [from] stays below until [fade] has brought the new one up. */
internal class PageTurn<T : Any>(val from: T?, val alive: List<T>) {
    val fade = Animatable(if (from == null) 1f else 0f)
    var done by mutableStateOf(from == null)
}

/** Which pages exist after each change. */
internal class PageTurns<T : Any> {
    private var last: PageTurn<T>? = null
    private var front: T? = null

    fun turn(to: T, keep: Set<T>): PageTurn<T> {
        val from = front?.takeIf { it != to }
        // In the order they were opened, so none of them is moved in the composition.
        val alive = (last?.alive.orEmpty().filter { it in keep || it == from || it == to } + to).distinct()
        front = to
        return PageTurn(from, alive).also { last = it }
    }
}
