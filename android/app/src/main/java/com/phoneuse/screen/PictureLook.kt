package com.phoneuse.screen

import kotlin.math.abs

/** 一张截图缩成几十列的明暗。游戏没有控件清单，画面变没变、停没停，只能这样比。 */
class PictureLook(
    val columns: Int,
    private val cells: ByteArray,
    /** 被米洛自己的悬浮条盖住的格子：那里看见的不是游戏，不比。 */
    private val covered: Set<Int> = emptySet(),
) {
    private val rows = cells.size / columns

    private fun moved(other: PictureLook, i: Int) = i !in covered && i !in other.covered && abs((cells[i].toInt() and 255) - (other.cells[i].toInt() and 255)) > CELL

    /** 是不是同一个样子：倒计时跳一下、背景闪一下不算变；转了屏就算变了。 */
    fun same(other: PictureLook): Boolean =
        columns == other.columns && cells.size == other.cells.size && cells.indices.count { moved(other, it) } <= FEW

    /** 只比 ([fx], [fy]) 周围一小块，位置按宽高的几分之几说。 */
    fun sameAt(other: PictureLook, fx: Double, fy: Double): Boolean {
        if (columns != other.columns || cells.size != other.cells.size) return false
        val c = (fx * columns).toInt().coerceIn(0, columns - 1)
        val r = (fy * rows).toInt().coerceIn(0, rows - 1)
        val around = (r - 1..r + 1).flatMap { y -> (c - 1..c + 1).map { x -> y to x } }.filter { (y, x) -> y in 0 until rows && x in 0 until columns }
        return around.count { (y, x) -> moved(other, y * columns + x) } <= 1
    }

    companion object {
        const val COLUMNS = 48
        private const val CELL = 14
        private const val FEW = 4

        /** 从 [width]×[height] 的像素（ARGB）算；每格隔几点取一个，够用又快。[dock] 是悬浮条在这张图上的位置。 */
        fun of(width: Int, height: Int, argb: IntArray, dock: Bounds? = null): PictureLook {
            val rows = (COLUMNS.toLong() * height / width).toInt().coerceAtLeast(1)
            val step = (width / COLUMNS / 6).coerceAtLeast(1)
            val cells = ByteArray(COLUMNS * rows)
            val covered = HashSet<Int>()
            for (r in 0 until rows) for (c in 0 until COLUMNS) {
                var sum = 0L
                var n = 0
                for (y in r * height / rows until (r + 1) * height / rows step step) for (x in c * width / COLUMNS until (c + 1) * width / COLUMNS step step) {
                    val p = argb[y * width + x]
                    sum += (299 * (p shr 16 and 255) + 587 * (p shr 8 and 255) + 114 * (p and 255)) / 1000
                    n++
                }
                cells[r * COLUMNS + c] = (if (n == 0) 0 else sum / n).toInt().toByte()
                if (dock != null && c * width / COLUMNS < dock.right && (c + 1) * width / COLUMNS > dock.left &&
                    r * height / rows < dock.bottom && (r + 1) * height / rows > dock.top
                ) covered += r * COLUMNS + c
            }
            return PictureLook(COLUMNS, cells, covered)
        }
    }
}
