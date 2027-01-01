package com.phoneuse.agent

import com.phoneuse.screen.PictureLook

/** 没有控件清单的画面：隔一会儿看一眼，停下来就走，不死等。 */
internal class PictureSettle(
    private val clock: () -> Long,
    private val pause: suspend (Long) -> Unit,
    /** 用户插话、点了屏幕，就别等了。 */
    private val stop: () -> Boolean = { false },
    private val look: suspend () -> PictureLook?,
) {
    /** [settle] 看着停下来的最后一眼：接着等自己回合时不用再看一遍。 */
    private var stood: PictureLook? = null

    /**
     * 动作（[since] 时做的）之后等画面停：连着两眼一样就是停了；一直在动的（战斗、动画）到 [CAP_MS] 就算。
     * 和动作之前 [before] 还一样的多等一会儿，免得把反应慢当成没反应。
     * [live]：画面自己一直在动的游戏，抢的是时间，一有变化就走。
     */
    suspend fun settle(since: Long, before: PictureLook?, live: Boolean = false): String {
        stood = null
        until(since + FIRST_MS)
        var last: PictureLook? = null
        while (true) {
            val at = clock()
            val now = look() ?: return "+unseen"
            val spent = clock() - since
            val moved = before == null || !before.same(now)
            if (live && moved) return "+live"
            if (last?.same(now) == true && (moved || spent >= UNMOVED_MS)) return now.also { stood = it }.let { if (moved) "+still" else "+unmoved" }
            if (spent >= CAP_MS || stop()) return "+moving"
            last = now
            until(at + GAP_MS)
        }
    }

    /** 等到又轮到自己：[mine] 认得出那个只在自己回合才有的按钮。返回 false = 没等到（一直没动静，或者等满了）。 */
    suspend fun awaitTurn(maxMs: Long = TURN_MS, mine: (PictureLook) -> Boolean): Boolean {
        val since = clock()
        var last = stood
        stood = null
        if (last != null && mine(last)) return true
        if (last != null) until(since + GAP_MS)
        var movedAt = since
        while (true) {
            val at = clock()
            val now = look() ?: return false
            val still = last?.same(now) == true
            // 一上来按钮就在，或者按钮回来了而且画面停住了。
            if (mine(now) && (last == null || still)) return true
            if (!still) movedAt = at
            if (at - since >= maxMs || at - movedAt >= REST_MS || stop()) return false
            last = now
            until(at + GAP_MS)
        }
    }

    private suspend fun until(at: Long) {
        val wait = at - clock()
        if (wait > 0) pause(wait)
    }

    companion object {
        const val FIRST_MS = 300L
        /** 系统最快三分之一秒给一张截图。 */
        const val GAP_MS = 345L
        const val UNMOVED_MS = 900L
        const val CAP_MS = 1_100L
        const val TURN_MS = 12_000L
        /** 别人半天没动静：交给模型看一眼，可能是弹窗，也可能这局完了。 */
        const val REST_MS = 3_500L
    }
}
