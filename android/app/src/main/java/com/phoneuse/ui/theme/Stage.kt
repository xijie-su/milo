package com.phoneuse.ui.theme

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** 每位秘书有自己的一束光：头像圈里的底色、背后那片颜色都从这里来。和电脑、苹果版 Look/Stage.swift 用同一组数。 */
class SecretaryLight(val top: Color, val mid: Color, val topDark: Color, val midDark: Color, val ringTop: Color, val ringLow: Color)

val Secretary.light: SecretaryLight
    get() = when (this) {
        Secretary.YAOGUANG -> SecretaryLight(Color(0xFFF6D3D8), Color(0xFFFBE9E0), Color(0xFF4A2735), Color(0xFF201418), Color(0xFFFFF1EE), Color(0xFFEBB9BC))
        Secretary.TIANXUAN -> SecretaryLight(Color(0xFFBFE8DD), Color(0xFFE6F4E8), Color(0xFF144538), Color(0xFF0E1C18), Color(0xFFF0FBF6), Color(0xFF9BD3C3))
        Secretary.KAIYANG -> SecretaryLight(Color(0xFFC7DAF5), Color(0xFFE6EEF9), Color(0xFF1E3558), Color(0xFF101722), Color(0xFFF1F6FE), Color(0xFFA5C1E8))
        Secretary.YUHENG -> SecretaryLight(Color(0xFFF5DBB0), Color(0xFFFBF1DD), Color(0xFF4C371B), Color(0xFF1D1812), Color(0xFFFFF8EA), Color(0xFFE5C588))
        Secretary.FREYA -> SecretaryLight(Color(0xFFBEE3F2), Color(0xFFE6F5F8), Color(0xFF123F52), Color(0xFF0D1A20), Color(0xFFF0FAFD), Color(0xFF98CBE0))
        Secretary.CLARA -> SecretaryLight(Color(0xFFDCD3F0), Color(0xFFF1ECF8), Color(0xFF352B52), Color(0xFF181523), Color(0xFFF8F5FD), Color(0xFFC0B2E0))
        Secretary.OSCAR -> SecretaryLight(Color(0xFFF0C9C0), Color(0xFFF9E6E0), Color(0xFF4F261F), Color(0xFF201311), Color(0xFFFEF3F0), Color(0xFFE0A699))
        Secretary.FELIX -> SecretaryLight(Color(0xFFD6E5B4), Color(0xFFF0F5DF), Color(0xFF34431A), Color(0xFF171C10), Color(0xFFF9FCEF), Color(0xFFB9CF8A))
    }

/** 秘书身后的光：上面偏左一束，右边一束淡一点的，往下化进页面底色里。[strength] 在画的时候才读。 */
@Composable
fun StageLight(who: Secretary, modifier: Modifier = Modifier, strength: () -> Float = { 1f }) {
    val dark = pu.dark
    val a by animateColorAsState(if (dark) who.light.topDark else who.light.top, tween(420), label = "stageTop")
    val b by animateColorAsState(if (dark) who.light.midDark else who.light.mid, tween(420), label = "stageMid")
    val window = LocalWindowInfo.current.containerSize.width
    // On a wide screen the page is a column in the middle: the light goes past it to both edges of the window.
    val wide = Modifier.layout { light, limits ->
        val side = (window - limits.maxWidth).coerceAtLeast(0)
        val placed = light.measure(limits.copy(minWidth = 0, maxWidth = limits.maxWidth + 2 * side))
        layout(limits.maxWidth, placed.height) { placed.place(-side, 0) }
    }
    Canvas(modifier.then(wide).fillMaxSize()) {
        val k = strength()
        if (k <= 0f) return@Canvas
        val w = size.width
        // Never past the lower end, where a flat, wide page would cut it off in a line.
        val r = maxOf(w * 0.95f, size.height * 0.52f).coerceAtMost(size.height * 0.94f)
        fun fade(c: Color, most: Float = 1f) = listOf(c.copy(alpha = most * k), c.copy(alpha = 0f))
        drawRect(Brush.verticalGradient(fade(b), endY = size.height * 0.8f))
        drawRect(Brush.radialGradient(fade(a), Offset(w * 0.24f, size.height * 0.05f), r))
        drawRect(Brush.radialGradient(fade(a, 0.75f), Offset(w * 0.95f, size.height * 0.34f), r * 0.7f))
    }
}

/** 现在这位秘书的光色，给卡片、顶栏这些小地方用。 */
@Composable
fun stageTint(): Color = secretary().light.let { if (pu.dark) it.topDark else it.top }

/** 一张卡片：白底、大圆角、一层很轻的影子，不画边框。 */
@Composable
fun Modifier.card(shape: Shape = RoundedCornerShape(24.dp), lift: Dp = 10.dp): Modifier =
    shadow(if (pu.dark) 0.dp else lift, shape, ambientColor = Color.Black.copy(alpha = 0.10f), spotColor = Color.Black.copy(alpha = 0.12f))
        .clip(shape).background(pu.surface)
