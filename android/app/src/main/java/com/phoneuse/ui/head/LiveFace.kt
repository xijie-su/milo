package com.phoneuse.ui.head

import android.graphics.SurfaceTexture
import android.provider.Settings
import android.view.TextureView
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.phoneuse.app.ReadAloud
import com.phoneuse.live.LiveAudio
import com.phoneuse.ui.LocalPageSeen
import com.phoneuse.ui.theme.Portrait
import com.phoneuse.ui.theme.Secretary

/** 画布比圆圈大一圈，转头时头发不会被切掉。 */
private const val ROOMY = 1.48f

/**
 * 圆圈里会说话、有表情的三维头像，[size] 是圆圈的直径。念回复时自己对口型。
 * [lookX]、[lookY] 是想让它看哪儿（-1..1）。画不了三维就还是平面头像。
 */
@Composable
fun LiveFace(who: Secretary, size: Dp, mood: HeadMood, ring: Color, modifier: Modifier = Modifier, lookX: Float = 0f, lookY: Float = 0f) {
    val context = LocalContext.current
    val reading by ReadAloud.speaking.collectAsState()
    val talking by LiveAudio.speaking.collectAsState()
    val speaking = reading || talking
    var ready by remember { mutableStateOf(false) }
    val seen = LocalPageSeen.current
    // 三维的慢慢盖上平面的，盖满了平面的才撤；要换回平面的就立刻换。
    val fade by animateFloatAsState(if (ready) 1f else 0f, if (ready) tween(180) else snap(), label = "head")
    val line = maxOf(1.dp, size * 0.028f)
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        Portrait(who, size, closed = { if (mood == HeadMood.ASLEEP) 1f else 0f }, ring = ring, bare = ready && fade >= 1f)
        if (!HeadGl.broken && !LocalInspectionMode.current) {
            val calm = remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
            AndroidView(
                factory = { HeadTexture(it) { on -> ready = on } },
                modifier = Modifier.layout { canvas, _ ->
                    val side = (size * ROOMY).roundToPx()
                    // 小头像按两倍大小画再缩回来：镜框、发丝这些细线才不起锯齿。画布本身就这么大，
                    // 不能只改缓冲区的大小：系统随时会把它改回去，那一下就只剩放大的一角。
                    val k = if (side <= 720) 2 else 1
                    val big = canvas.measure(Constraints.fixed(side * k, side * k))
                    val out = (size.roundToPx() - side) / 2
                    layout(size.roundToPx(), size.roundToPx()) {
                        big.placeWithLayer(out, out) {
                            scaleX = 1f / k
                            scaleY = 1f / k
                            transformOrigin = TransformOrigin(0f, 0f)
                            // 一点都不画的话画布不会上屏，就等不到“画好了”。
                            alpha = fade.coerceAtLeast(0.004f)
                        }
                    }
                },
                update = { v ->
                    v.face.motion.apply {
                        this.mood = mood
                        this.speaking = speaking
                        this.calm = calm
                        this.lookX = lookX.toDouble()
                        this.lookY = lookY.toDouble()
                        tone = if (reading) ReadAloud.tone else 0.0
                    }
                    v.onPage(seen)
                    v.face.show(who.name.lowercase(), ROOMY, line / size)
                },
            )
        }
    }
}

private class HeadTexture(context: android.content.Context, private val onReady: (Boolean) -> Unit) : TextureView(context), TextureView.SurfaceTextureListener {
    /** 画坏了要马上告诉界面；画好了得等画面真的上了屏（[onSurfaceTextureUpdated]），不然平面头像先撤掉，中间会空一下。 */
    val face = HeadGl.Face(context.applicationContext) { on -> if (!on) cover() }
    private var good = 0

    private fun cover() {
        good = 0
        onReady(false)
    }

    init {
        isOpaque = false
        surfaceTextureListener = this
    }

    private var visible = true
    private var onPage = true

    /** 所在的标签页在不在前面：不在就歇着，画面留着，回来接着动。 */
    fun onPage(on: Boolean) {
        if (onPage == on) return
        onPage = on
        face.shown(visible && onPage)
    }

    /** 整个窗口藏起来再出来，系统可能已经把画面收走了：先换平面的，画好了再换回来。 */
    override fun onVisibilityAggregated(isVisible: Boolean) {
        super.onVisibilityAggregated(isVisible)
        if (visible == isVisible) return
        visible = isVisible
        if (!isVisible) cover() else face.fresh()
        face.shown(visible && onPage)
    }

    override fun onSurfaceTextureAvailable(s: SurfaceTexture, w: Int, h: Int) = face.attach(s, w, h)

    override fun onSurfaceTextureSizeChanged(s: SurfaceTexture, w: Int, h: Int) {
        cover()
        face.resize(s, w, h)
    }

    /** 画布由画图的线程放掉，免得正画着就没了。 */
    override fun onSurfaceTextureDestroyed(s: SurfaceTexture): Boolean {
        cover()
        face.detach(s)
        return false
    }

    override fun onSurfaceTextureUpdated(s: SurfaceTexture) {
        // 第一次可能还是改大小之前剩下的旧画面，第二次才一定是新的。
        if (good >= 2 || face.drawn != HeadGl.pack(width, height)) return
        if (++good == 2) post { if (good >= 2) onReady(true) }
    }
}
