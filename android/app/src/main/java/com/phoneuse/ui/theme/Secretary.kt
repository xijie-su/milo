package com.phoneuse.ui.theme

import android.content.Context
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.phoneuse.R
import com.phoneuse.helper.CalledName
import com.phoneuse.i18n.cn

/**
 * 米洛的八位秘书。电脑版 `UI/Portrait.swift` 用同一套图、同样的叫法。
 * 每人一个三维头（[com.phoneuse.ui.head.LiveFace]，大一点的地方用）和三张平面图：平时、闭眼、说话，三张只差眼睛或嘴那一块，叠着淡入淡出就能眨眼、动嘴。
 */
enum class Secretary(private val zh: String, private val style: String, val man: Boolean, @DrawableRes val base: Int, @DrawableRes val blink: Int, @DrawableRes val talk: Int) {
    YAOGUANG("安娜", "温婉周到", false, R.drawable.sec_yaoguang_base, R.drawable.sec_yaoguang_blink, R.drawable.sec_yaoguang_talk),
    TIANXUAN("艾琳", "干练利落", false, R.drawable.sec_tianxuan_base, R.drawable.sec_tianxuan_blink, R.drawable.sec_tianxuan_talk),
    KAIYANG("里昂", "沉稳可靠", true, R.drawable.sec_kaiyang_base, R.drawable.sec_kaiyang_blink, R.drawable.sec_kaiyang_talk),
    YUHENG("伊森", "儒雅细致", true, R.drawable.sec_yuheng_base, R.drawable.sec_yuheng_blink, R.drawable.sec_yuheng_talk),
    FREYA("芙蕾雅", "明快开朗", false, R.drawable.sec_freya_base, R.drawable.sec_freya_blink, R.drawable.sec_freya_talk),
    CLARA("克拉拉", "从容优雅", false, R.drawable.sec_clara_base, R.drawable.sec_clara_blink, R.drawable.sec_clara_talk),
    OSCAR("奥斯卡", "稳重绅士", true, R.drawable.sec_oscar_base, R.drawable.sec_oscar_blink, R.drawable.sec_oscar_talk),
    FELIX("菲利克斯", "随和温暖", true, R.drawable.sec_felix_base, R.drawable.sec_felix_blink, R.drawable.sec_felix_talk),
    ;

    /** 用户起的名字，没起就是原来的。 */
    val label: String get() = given[name] ?: born
    val born: String get() = cn(zh)
    val about: String get() = cn(style)

    companion object {
        private const val FILE = "secretary"
        private const val NAMES = "secretary_names"
        private var chosen by mutableStateOf<Secretary?>(null)
        private var given by mutableStateOf(emptyMap<String, String>())

        /** 程序一启动就读用户起的名字。 */
        fun load(context: Context) {
            given = context.getSharedPreferences(NAMES, Context.MODE_PRIVATE).all.mapNotNull { (k, v) -> (v as? String)?.let { k to it } }.toMap()
        }

        /** 给 [who] 起名字，喊的、它自称的、界面上写的都是这个；空的就用回原名。 */
        fun rename(context: Context, who: Secretary, typed: String) {
            val name = CalledName.tidy(typed).takeIf { it.isNotEmpty() && it != who.born }
            given = if (name == null) given - who.name else given + (who.name to name)
            context.getSharedPreferences(NAMES, Context.MODE_PRIVATE).edit().apply { if (name == null) remove(who.name) else putString(who.name, name) }.apply()
        }

        fun givenTo(who: Secretary): String = given[who.name].orEmpty()

        /** 现在是哪位。手机念话是系统的女声，所以默认是安娜。 */
        fun now(context: Context): Secretary = chosen ?: context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(FILE, null)
            .let { saved -> entries.find { it.name == saved } ?: YAOGUANG }

        fun choose(context: Context, who: Secretary) {
            chosen = who
            context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putString(FILE, who.name).apply()
        }
    }
}

/** 点缀的淡金：头像的圈、标志。和电脑版 Theme.swift 的 gold 一样。 */
val Gold: Color @Composable get() = if (pu.dark) Color(0xFFE0C284) else Color(0xFFBF9A52)

/** 圆圈里的半身像，头发从圈上沿探出来一点。[closed] 眼睛闭上几分，[talk] 嘴张开几分，都是 0..1。[bare]：只画圆圈，人由三维头像画。 */
@Composable
fun Portrait(who: Secretary, size: Dp, modifier: Modifier = Modifier, closed: () -> Float = { 0f }, talk: () -> Float = { 0f }, ring: Color = Gold, bare: Boolean = false) {
    val line = maxOf(1.dp, size * 0.028f)
    Box(modifier.size(size).background(Brush.verticalGradient(listOf(who.light.ringTop, who.light.ringLow)), CircleShape).border(line, ring, CircleShape), contentAlignment = Alignment.Center) {
        if (bare) return@Box
        Box(
            Modifier.size(size).drawWithContent {
                // 下半边按圆圈裁，上半边放开，头发才能探出来。
                val w = this.size.width
                val inset = line.toPx()
                val shape = Path().apply {
                    moveTo(inset, w / 2)
                    lineTo(inset, -w * 0.2f)
                    lineTo(w - inset, -w * 0.2f)
                    lineTo(w - inset, w / 2)
                    arcTo(Rect(Offset(w / 2, w / 2), w / 2 - inset), 0f, 180f, false)
                    close()
                }
                clipPath(shape) { this@drawWithContent.drawContent() }
            },
            contentAlignment = Alignment.Center,
        ) {
            Face(who.base, size) { 1f }
            Face(who.blink, size, closed)
            Face(who.talk, size, talk)
        }
    }
}

@Composable
private fun Face(@DrawableRes id: Int, size: Dp, shown: () -> Float) {
    // 透明度在画的时候才读：动嘴、眨眼时只重画，不重排。
    Image(ImageBitmap.imageResource(id), null, Modifier.requiredSize(size * 1.18f).graphicsLayer { alpha = shown() }, filterQuality = FilterQuality.High)
}

@Composable
fun secretary(): Secretary = Secretary.now(LocalContext.current)
