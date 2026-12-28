package com.phoneuse.ui.chat

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.max

/**
 * 首页大头像多大、放哪儿。只看屏幕，不看键盘：键盘上来时头像原地不动，挡到了就淡出，绝不跟着键盘缩和跑。
 * 纯计算，各种屏幕在 HomeLayoutTest 里逐个算过。
 */
internal object HomeLayout {
    data class Face(val size: Dp, val top: Dp) {
        val bottom get() = top + size
    }

    /** 顶栏连同它下面一点空。 */
    private val BAR = 64.dp
    private val SMALLEST = 72.dp
    val GAP = 22.dp

    /** 头像下面那几行要多高：问候、一句话，和（有别的设备时）一排设备。 */
    fun words(fontScale: Float) = GAP + (34 + 6 + 23).dp * fontScale.coerceAtLeast(1f)
    fun below(fontScale: Float, cards: Boolean) = words(fontScale) + if (cards) 22.dp + CARD.coerceAtLeast((24 + 36 * fontScale).dp) + 12.dp else 12.dp

    /** [width]、[height]：没有键盘时这一块的大小；[inset]：状态栏。null：放不下大头像，用顶栏的小头像。 */
    fun place(width: Dp, height: Dp, inset: Dp, fontScale: Float, cards: Boolean): Face? {
        val room = height - inset
        val rest = below(fontScale, cards)
        val size = min(min(248.dp, room * 0.36f), min(width * 0.62f, room - BAR - rest))
        if (size < SMALLEST) return null
        return Face(size, inset + max(BAR, min(room * 0.46f - size, room - rest - size)))
    }

    /** 键盘上来后只剩 [free] 高，头像还露多少：露得全是 1，挡到下巴以上就是 0。 */
    fun shown(face: Face, free: Dp): Float = ((free - (face.bottom - face.size * 0.12f)) / (face.size * 0.12f)).coerceIn(0f, 1f)

    val CARD = 60.dp
}

/** The home screen's row of devices as last seen, so it is there from the first frame. */
internal object DeviceNames {
    fun last(context: android.content.Context): List<String> =
        context.getSharedPreferences("home", 0).getString("devices", "").orEmpty().split("\n").filter { it.isNotBlank() }

    fun keep(context: android.content.Context, names: List<String>) =
        context.getSharedPreferences("home", 0).edit().putString("devices", names.joinToString("\n")).apply()
}
