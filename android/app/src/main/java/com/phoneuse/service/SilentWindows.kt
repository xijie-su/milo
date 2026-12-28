package com.phoneuse.service

import java.util.concurrent.ConcurrentHashMap

/**
 * 不回应读屏请求的窗口，多数是游戏。系统每问一次要白等 5 秒，一步操作要问三次。
 * 认出一次之后就不再等它，当作没有文字的画面、只看截图；隔一阵在后台再问一次，它肯答了才恢复。
 */
internal class SilentWindows(private val clock: () -> Long) {
    private class Silent(var askedAt: Long, var asking: Boolean = false)

    private val silent = ConcurrentHashMap<Int, Silent>()
    private val packages = ConcurrentHashMap<Int, String>()

    /** 窗口是哪个应用的：不回应的窗口自己说不出来，从它打开时的通知里记下。 */
    fun opened(windowId: Int, packageName: String?) {
        if (windowId >= 0 && packageName != null) packages[windowId] = packageName
    }

    fun packageOf(windowId: Int): String? = packages[windowId]

    fun isSilent(windowId: Int): Boolean = silent.containsKey(windowId)

    /** 问过一次的结果：等了 [tookMs]，[answered] 表示有没有回应。 */
    fun asked(windowId: Int, tookMs: Long, answered: Boolean) {
        when {
            answered -> silent.remove(windowId)
            tookMs >= GAVE_UP_MS || silent.containsKey(windowId) -> silent[windowId] = Silent(clock())
        }
    }

    /** 该在后台再问一次了吗；返回 true 就算已经去问了。 */
    fun askAgain(windowId: Int): Boolean {
        val s = silent[windowId] ?: return false
        synchronized(s) {
            if (s.asking || clock() - s.askedAt < RETRY_MS) return false
            s.asking = true
            return true
        }
    }

    /** 已经关掉的窗口不用再记。 */
    fun keepOnly(windowIds: Set<Int>) {
        silent.keys.retainAll(windowIds)
        packages.keys.retainAll(windowIds)
    }

    private companion object {
        /** 系统自己等 5 秒才放弃；很快就说没有的，是正在切换的窗口，不算。 */
        const val GAVE_UP_MS = 3_000L
        const val RETRY_MS = 10_000L
    }
}
