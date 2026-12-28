package com.phoneuse.bubble

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.phoneuse.ui.head.LiveFace
import com.phoneuse.ui.theme.BuddyMood
import com.phoneuse.ui.theme.Gold
import com.phoneuse.ui.theme.head
import com.phoneuse.ui.theme.pu
import com.phoneuse.ui.theme.ringColor
import com.phoneuse.ui.theme.secretary
import kotlin.math.sin

/**
 * 桌面上的米洛：秘书的三维头像，和电脑上的是同一套，说话对口型。A ring follows the voice and a gold arc turns while it works.
 * With nothing to do it only blinks and glances now and then, so hardly any frames are drawn over the app underneath.
 */
@Composable
internal fun OrbFace(state: BubbleState, asking: Boolean, level: () -> Float, size: Dp, lookX: Float = 0f, modifier: Modifier = Modifier) {
    val c = pu
    val gold = Gold
    val working = state.running && state.busy
    val mood = when {
        asking -> BuddyMood.ASKING
        state.voice -> BuddyMood.LISTENING
        working -> BuddyMood.WORKING
        else -> BuddyMood.IDLE
    }
    var time by remember { mutableLongStateOf(0L) }
    var loud by remember { mutableFloatStateOf(0f) }
    if (state.voice || working) {
        LaunchedEffect(state.voice) {
            while (true) withFrameMillis {
                time = it
                // Follows the voice up at once and down slowly, so the ring does not flicker between words.
                val now = if (state.voice) level() else 0f
                loud = if (now > loud) now else loud + (now - loud) * 0.12f
            }
        }
    } else {
        loud = 0f
    }
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            // 脚下一团淡影，花背景上也看得清
            val low = Offset(center.x, center.y + this.size.minDimension * 0.05f)
            drawCircle(Brush.radialGradient(0.55f to Color.Black.copy(alpha = 0.26f), 1f to Color.Transparent, center = low, radius = this.size.minDimension * 0.45f), this.size.minDimension * 0.45f, low)
            if (state.voice) {
                val breath = 0.5f + 0.5f * sin(time / 420.0).toFloat()
                val w = (2.5f + 4.5f * loud).dp.toPx()
                drawCircle(c.accent.copy(alpha = 0.12f + 0.14f * loud))
                drawCircle(c.accent.copy(alpha = (0.55f + 0.45f * maxOf(loud, breath * 0.4f)).coerceAtMost(1f)), this.size.minDimension / 2 - w / 2, style = Stroke(w))
            } else if (working) {
                val w = 3.dp.toPx()
                val box = Size(this.size.width - w, this.size.height - w)
                drawArc(c.accentSoft, 0f, 360f, false, Offset(w / 2, w / 2), box, style = Stroke(w))
                drawArc(gold, time / 4f % 360f, 100f, false, Offset(w / 2, w / 2), box, style = Stroke(w, cap = StrokeCap.Round))
            }
        }
        LiveFace(secretary(), size * 0.8f, mood.head, ringColor(mood), lookX = lookX)
    }
}
