package com.phoneuse.ui.theme

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.phoneuse.ui.head.HeadMood
import com.phoneuse.ui.head.LiveFace

/** What the agent is doing, shown on its face. */
enum class BuddyMood { IDLE, LISTENING, THINKING, WORKING, ASKING, HAPPY }

internal val BuddyMood.head: HeadMood
    get() = when (this) {
        BuddyMood.IDLE -> HeadMood.IDLE
        BuddyMood.LISTENING -> HeadMood.LISTENING
        BuddyMood.THINKING -> HeadMood.THINKING
        BuddyMood.WORKING -> HeadMood.WORKING
        BuddyMood.ASKING -> HeadMood.ASKING
        BuddyMood.HAPPY -> HeadMood.DONE
    }

/** 现在这位秘书的头像。圈的颜色说明在干什么：平时淡金，听的时候墨绿，等你拿主意时橙。旁边总有文字。
 * [live]：会说话、有表情的三维头；小图标大小的地方用平面的就够了。 */
@Composable
fun Buddy(
    size: Dp,
    modifier: Modifier = Modifier,
    mood: BuddyMood = BuddyMood.IDLE,
    level: Float = 0f,
    live: Boolean = size >= 64.dp,
) {
    // A blink every few seconds, sometimes a double one.
    val shut by rememberInfiniteTransition(label = "buddy").animateFloat(
        0f, 0f,
        infiniteRepeatable(
            keyframes {
                durationMillis = 7200
                0f at 3400
                1f at 3480
                1f at 3560
                0f at 3640
                0f at 6200
                1f at 6270
                1f at 6330
                0f at 6400
            },
        ),
        label = "blink",
    )
    val loud by animateFloatAsState(level, spring(stiffness = Spring.StiffnessMediumLow), label = "loud")
    val accent = pu.accent
    Box(
        modifier.size(size).drawBehind {
            if (mood == BuddyMood.LISTENING) drawCircle(accent.copy(alpha = 0.35f), this.size.minDimension / 2 * (1.04f + 0.14f * loud), style = Stroke(2.dp.toPx()))
        },
        contentAlignment = Alignment.Center,
    ) { if (live) LiveFace(secretary(), size, mood.head, if (size >= 120.dp && ringColor(mood) == Gold) Color.White.copy(alpha = 0.9f) else ringColor(mood)) else Portrait(secretary(), size, closed = { shut }, ring = ringColor(mood)) }
}

@Composable
internal fun ringColor(mood: BuddyMood) = when (mood) {
    BuddyMood.LISTENING -> pu.accent
    BuddyMood.ASKING -> Amber
    BuddyMood.HAPPY -> pu.success
    else -> Gold
}

private val Amber = androidx.compose.ui.graphics.Color(0xFFE8932B)
