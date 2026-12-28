package com.phoneuse.ui.head

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES30
import android.opengl.GLUtils
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import android.util.Log
import java.nio.Buffer

/**
 * 画三维头像。屏幕上不管有几个头，都在这一个线程、一套显卡环境里画；模型一次只留一个。
 * 画法和电脑版 `HeadRenderer.swift` 是同一套式子。没事做的时候一帧都不画，只在眨眼、转头、说话时画。
 */
object HeadGl {
    private const val TAG = "HeadGl"
    private const val FRAME_MS = 33L

    private val handler by lazy { Handler(HandlerThread("milo-head", Process.THREAD_PRIORITY_DISPLAY).apply { start() }.looper) }
    private val main = Handler(Looper.getMainLooper())

    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var config: EGLConfig? = null
    private var program = 0
    private val at = HashMap<String, Int>()
    private var model: Loaded? = null

    /** 现在是哪位秘书：各处的头像都是同一位，换人时一起换。 */
    private var who = ""
    private var failures = 0
    private var failedAt = 0.0

    /** 屏幕亮着没有。锁屏后系统不收走画布，得自己停下，不然黑着屏还在眨眼、费电。 */
    private var lit = true
    private var watching = false
    private val faces = HashSet<Face>()

    /** 这台手机画不了：以后都用平面头像。 */
    @Volatile
    var broken = false
        private set

    private class Loaded(val who: String, val m: HeadModel, val vao: IntArray, val buffers: IntArray, val textures: IntArray)

    /** 一个头：一块画布加它自己的动作。 */
    class Face(private val app: Context, private val onReady: (Boolean) -> Unit) {
        val motion = HeadMotion()
        private var ratio = 1f
        private var inset = 0f
        private var surface: EGLSurface? = null
        private var w = 0
        private var h = 0
        private var ready = false
        private var shown = true

        /** 已经按这个大小（宽在高位、高在低位）画好上交的画布；0 是还没有。界面靠它认出哪些是改大小之前画的旧画面。 */
        @Volatile
        var drawn = 0L
            private set

        /** 停稳了也还要再画几帧：界面要等到新画面真的上屏，才敢把平面头像撤掉。 */
        private var owed = 0
        private val frame = Runnable { frame() }

        /** [ratio]：画布边长是圆圈直径的几倍；[inset]：圈的边框占直径多少。 */
        fun show(who: String, ratio: Float, inset: Float) = post {
            HeadGl.who = who
            this.ratio = ratio
            this.inset = inset
        }

        /** 心情、说话这些变了：接着画。 */
        fun nudge() = post {}

        fun attach(texture: Any, w: Int, h: Int) = post {
            if (!start()) return@post
            watch(app)
            faces += this
            motion.fresh()
            open(texture, w, h)
        }

        /** 从正脸重新开始：刚才露着的是平面头像，它就是正脸，接上去才不会一下子歪过去。 */
        fun fresh() = post {
            motion.fresh()
            owed = 3
        }

        /** 所在的界面看得见没有。 */
        fun shown(on: Boolean) = post { shown = on }

        fun resize(texture: SurfaceTexture, w: Int, h: Int) = post {
            close()
            open(texture, w, h)
        }

        /** 改大小就重开一块：接着用旧的，头一两帧会按新大小画进旧画布，只露出放大的一角。 */
        private fun open(texture: Any, w: Int, h: Int) {
            this.w = w
            this.h = h
            drawn = 0
            owed = 3
            surface = EGL14.eglCreateWindowSurface(display, config, texture, intArrayOf(EGL14.EGL_NONE), 0).takeIf { it != EGL14.EGL_NO_SURFACE }
        }

        private fun close() {
            surface?.let {
                EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                EGL14.eglDestroySurface(display, it)
            }
            surface = null
        }

        fun detach(texture: SurfaceTexture) {
            handler.post {
                handler.removeCallbacks(frame)
                faces -= this
                close()
                tell(false)
                texture.release()
            }
        }

        private fun post(change: () -> Unit) {
            if (broken) return
            handler.post {
                runCatching(change).onFailure { fail(it) }
                handler.removeCallbacks(frame)
                handler.post(frame)
            }
        }

        private fun frame() {
            val s = surface ?: return
            if (broken || !lit || !shown || who.isEmpty() || w < 8 || h < 8) return
            val from = SystemClock.uptimeMillis()
            runCatching {
                check(EGL14.eglMakeCurrent(display, s, s, context)) { "makeCurrent ${EGL14.eglGetError()}" }
                val l = model?.takeIf { it.who == who } ?: load(app, who).also { model = it }
                draw(l, motion.step(seconds()), w, h, ratio, inset)
                EGL14.eglSwapBuffers(display, s)
                drawn = pack(w, h)
                tell(true)
            }.onFailure { return fail(it) }
            // 停稳了就歇着，到下次眨眼再起来。
            if (owed > 0) {
                owed--
                handler.postDelayed(frame, FRAME_MS)
                return
            }
            val wait = if (motion.resting) ((motion.wake - seconds()) * 1000).coerceIn(20.0, 3.6e6).toLong() else FRAME_MS - (SystemClock.uptimeMillis() - from)
            if (motion.resting && motion.wake == Double.MAX_VALUE) return
            handler.postDelayed(frame, wait.coerceAtLeast(1))
        }

        private fun fail(e: Throwable) {
            Log.w(TAG, "三维头像画不了", e)
            tell(false)
            drop()
            // 偶尔一次（比如显存紧张）过两秒再试；一分钟里坏了三次，就一直用平面的，免得两种头像来回换着闪。
            if (seconds() - failedAt > 60) failures = 0
            failedAt = seconds()
            if (++failures >= 3) broken = true else handler.postDelayed(frame, 2000)
        }

        private fun tell(on: Boolean) {
            if (ready == on) return
            ready = on
            main.post { onReady(on) }
        }
    }

    fun pack(w: Int, h: Int): Long = (w.toLong() shl 32) or h.toLong()

    fun seconds(): Double = SystemClock.uptimeMillis() / 1000.0

    private fun watch(app: Context) {
        if (watching) return
        watching = true
        lit = app.getSystemService(PowerManager::class.java).isInteractive
        val screen = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                lit = intent.action == Intent.ACTION_SCREEN_ON
                if (lit) faces.forEach { it.nudge() }
            }
        }
        app.registerReceiver(screen, IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) }, null, handler)
    }

    private fun start(): Boolean {
        if (context != EGL14.EGL_NO_CONTEXT) return true
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(EGL14.eglInitialize(display, IntArray(2), 0, IntArray(2), 0)) { "eglInitialize" }
        val found = arrayOfNulls<EGLConfig>(1)
        val n = IntArray(1)
        for (samples in intArrayOf(4, 0)) {
            val want = intArrayOf(
                EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8, EGL14.EGL_DEPTH_SIZE, 24,
                EGL14.EGL_SAMPLE_BUFFERS, if (samples > 0) 1 else 0, EGL14.EGL_SAMPLES, samples, EGL14.EGL_NONE,
            )
            if (EGL14.eglChooseConfig(display, want, 0, found, 0, 1, n, 0) && n[0] > 0) break
        }
        config = checkNotNull(found[0]) { "没有合适的画布格式" }
        context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        check(context != EGL14.EGL_NO_CONTEXT) { "eglCreateContext" }
        return true
    }

    private fun build(): Int {
        fun part(type: Int, code: String): Int {
            val s = GLES30.glCreateShader(type)
            GLES30.glShaderSource(s, code)
            GLES30.glCompileShader(s)
            val ok = IntArray(1)
            GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0)
            check(ok[0] != 0) { GLES30.glGetShaderInfoLog(s) }
            return s
        }
        val p = GLES30.glCreateProgram()
        GLES30.glAttachShader(p, part(GLES30.GL_VERTEX_SHADER, HeadShader.VERTEX))
        GLES30.glAttachShader(p, part(GLES30.GL_FRAGMENT_SHADER, HeadShader.FRAGMENT))
        GLES30.glLinkProgram(p)
        val ok = IntArray(1)
        GLES30.glGetProgramiv(p, GLES30.GL_LINK_STATUS, ok, 0)
        check(ok[0] != 0) { GLES30.glGetProgramInfoLog(p) }
        at.clear()
        for (k in listOf("turn", "gaze", "pivot", "eyeL", "eyeR", "box", "clip", "wrinkle", "w0", "w1", "misc", "face", "alpha", "wrinkles", "atlas")) at[k] = GLES30.glGetUniformLocation(p, k)
        return p
    }

    /** 放掉现在这位占的显存，等显卡真的放完再往下走。 */
    private fun drop() {
        val l = model ?: return
        model = null
        GLES30.glBindVertexArray(0)
        GLES30.glDeleteVertexArrays(2, l.vao, 0)
        GLES30.glDeleteBuffers(3, l.buffers, 0)
        GLES30.glDeleteTextures(4, l.textures, 0)
        GLES30.glFinish()
    }

    private fun load(app: Context, who: String): Loaded {
        val began = SystemClock.uptimeMillis()
        if (program == 0) program = build()
        drop()
        val m = HeadModel.parse(app.assets.open("secretaries/$who.head").use { it.readBytes() })
        val buffers = IntArray(3).also { GLES30.glGenBuffers(3, it, 0) }
        fun fill(kind: Int, id: Int, b: Buffer) {
            GLES30.glBindBuffer(kind, id)
            GLES30.glBufferData(kind, b.remaining(), b, GLES30.GL_STATIC_DRAW)
        }
        // 两套接法：会动的那批面多接 7 列位移，其余的位移是 0。
        val vao = IntArray(2).also { GLES30.glGenVertexArrays(2, it, 0) }
        GLES30.glBindVertexArray(0)
        fill(GLES30.GL_ARRAY_BUFFER, buffers[0], m.points)
        fill(GLES30.GL_ARRAY_BUFFER, buffers[1], m.morphs)
        for (k in 0..1) {
            GLES30.glBindVertexArray(vao[k])
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, buffers[0])
            fun col(i: Int, n: Int, type: Int, norm: Boolean, stride: Int, off: Int) {
                GLES30.glEnableVertexAttribArray(i)
                GLES30.glVertexAttribPointer(i, n, type, norm, stride, off)
            }
            col(0, 4, GLES30.GL_SHORT, false, HeadModel.STRIDE, 0)
            col(1, 4, GLES30.GL_BYTE, true, HeadModel.STRIDE, 8)
            col(2, 2, GLES30.GL_UNSIGNED_SHORT, true, HeadModel.STRIDE, 12)
            col(3, 2, GLES30.GL_UNSIGNED_SHORT, true, HeadModel.STRIDE, 16)
            col(4, 4, GLES30.GL_UNSIGNED_BYTE, true, HeadModel.STRIDE, 20)
            col(5, 4, GLES30.GL_UNSIGNED_BYTE, false, HeadModel.STRIDE, 24)
            if (k == 0) {
                GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, buffers[1])
                for (i in 0 until 7) col(6 + i, 4, GLES30.GL_SHORT, false, HeadModel.MORPH_STRIDE, i * 8)
                fill(GLES30.GL_ELEMENT_ARRAY_BUFFER, buffers[2], m.index)
            } else {
                GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, buffers[2])
            }
        }
        GLES30.glBindVertexArray(0)
        for (i in 0 until 7) GLES30.glVertexAttrib4f(6 + i, 0f, 0f, 0f, 0f)
        val textures = IntArray(4).also { GLES30.glGenTextures(4, it, 0) }
        listOf("face", "alpha", "wrinkle", "atlas").forEachIndexed { i, name ->
            val b = m.picture(name)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, textures[i])
            GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, b, 0)
            b.recycle()
            GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR_MIPMAP_LINEAR)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
        }
        m.forget()
        val e = GLES30.glGetError()
        check(e == GLES30.GL_NO_ERROR) { "装模型时显卡报错 $e" }
        Log.i(TAG, "$who：${m.tris.sum()} 个三角面，装好用了 ${SystemClock.uptimeMillis() - began} 毫秒")
        return Loaded(who, m, vao, buffers, textures)
    }

    private fun draw(l: Loaded, p: HeadPose, w: Int, h: Int, ratio: Float, inset: Float) {
        val m = l.m
        GLES30.glViewport(0, 0, w, h)
        GLES30.glClearColor(0f, 0f, 0f, 0f)
        GLES30.glDepthMask(true)
        GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT or GLES30.GL_DEPTH_BUFFER_BIT)
        GLES30.glEnable(GLES30.GL_DEPTH_TEST)
        GLES30.glUseProgram(program)
        fun v4(k: String, a: Float, b: Float, c: Float, d: Float) = GLES30.glUniform4f(at.getValue(k), a, b, c, d)
        GLES30.glUniformMatrix3fv(at.getValue("turn"), 1, true, turn(p.yaw, p.pitch, p.roll), 0)
        GLES30.glUniformMatrix3fv(at.getValue("gaze"), 1, true, turn(p.gazeX, p.gazeY, 0f), 0)
        v4("pivot", m.pivot[0], m.pivot[1], m.pivot[2], 0f)
        v4("eyeL", m.eyeL[0], m.eyeL[1], m.eyeL[2], m.iris[0])
        v4("eyeR", m.eyeR[0], m.eyeR[1], m.eyeR[2], m.iris[1])
        // 圆圈直径等于平面头像边长的 1/1.18，人往上抬 1.5%：和平面头像严丝合缝。
        val circle = m.crop[2] / 1.18f
        val cx = m.crop[0] + m.crop[2] / 2
        val cy = m.crop[1] + m.crop[2] / 2
        v4("box", cx, cy, circle * ratio / 2, 0f)
        v4("clip", cx, cy, circle * (0.5f - inset), 0f)
        v4("wrinkle", m.wrinkle[0], m.wrinkle[1], m.wrinkle[2], m.wrinkle[3])
        val s = p.w
        val open = ((s[0] + 0.6f * s[2] + 0.3f * s[1]) / 0.3f).coerceIn(0f, 1f)
        val shut = s[6].coerceIn(0f, 1f)
        v4("w0", s[0], s[1], s[2], s[3])
        v4("w1", s[4], s[5], s[6], 0.42f + 0.58f * open * open * (3 - 2 * open))
        v4("misc", m.size, 4 * shut + 12 * shut * (1 - shut), m.perPixel, 0f)
        for ((i, k) in listOf("face", "alpha", "wrinkles", "atlas").withIndex()) {
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0 + i)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, l.textures[i])
            GLES30.glUniform1i(at.getValue(k), i)
        }
        fun tris(from: Int, count: Int) = GLES30.glDrawElements(GLES30.GL_TRIANGLES, count * 3, GLES30.GL_UNSIGNED_INT, from * 12)
        GLES30.glDisable(GLES30.GL_BLEND)
        GLES30.glBindVertexArray(l.vao[0])
        tris(0, m.tris[0])
        GLES30.glBindVertexArray(l.vao[1])
        tris(m.tris[0], m.tris[1])
        // 碎发最后画，半透明
        GLES30.glEnable(GLES30.GL_BLEND)
        GLES30.glBlendFunc(GLES30.GL_ONE, GLES30.GL_ONE_MINUS_SRC_ALPHA)
        GLES30.glDepthMask(false)
        tris(m.tris[0] + m.tris[1], m.tris[2])
        GLES30.glBindVertexArray(0)
    }
}

/** 和电脑版的 Metal shader 逐行对应。 */
private object HeadShader {
    private const val UNIFORMS = """
        uniform mat3 turn, gaze;
        uniform vec4 pivot, eyeL, eyeR, box, clip, wrinkle, w0, w1, misc;
    """

    const val VERTEX = """#version 300 es
        precision highp float;
        $UNIFORMS
        layout(location = 0) in vec4 p0;
        layout(location = 1) in vec4 n0;
        layout(location = 2) in vec2 t0;
        layout(location = 3) in vec2 t1;
        layout(location = 4) in vec4 c0;
        layout(location = 5) in vec4 m0;
        layout(location = 6) in vec4 d0;
        layout(location = 7) in vec4 d1;
        layout(location = 8) in vec4 d2;
        layout(location = 9) in vec4 d3;
        layout(location = 10) in vec4 d4;
        layout(location = 11) in vec4 d5;
        layout(location = 12) in vec4 d6;
        out vec2 uv0, uv1, eye, xy;
        out vec4 col;
        out vec3 n, nr;
        out float mask, front;
        flat out int mode;
        void main() {
            vec3 p = p0.xyz + d0.xyz * w0.x + d1.xyz * w0.y + d2.xyz * w0.z + d3.xyz * w0.w + d4.xyz * w1.x + d5.xyz * w1.y + d6.xyz * w1.z;
            p /= misc.z;
            n = n0.xyz;
            mode = int(m0.x + 0.5);
            eye = vec2(0.0);
            if (mode == 3 || mode == 4) {
                vec4 c = mode == 3 ? eyeL : eyeR;
                p = gaze * (p - c.xyz) + c.xyz;
                n = gaze * n;
                vec2 mid = c.xy + (gaze * vec3(0.0, 0.0, c.w * 2.05)).xy * 0.75;
                eye = (p.xy - mid) / c.w;
                p.z -= misc.y;
            }
            vec3 r = turn * (p - pivot.xyz) + pivot.xyz;
            p = mix(p, r, n0.w);
            nr = mix(n, turn * n, n0.w);
            xy = p.xy;
            gl_Position = vec4((p.x - box.x) / box.z, -(p.y - box.y) / box.z, -p.z / 3000.0, 1.0);
            uv0 = t0;
            uv1 = t1;
            col = c0;
            mask = m0.y / 255.0;
            front = m0.z / 255.0;
        }
    """

    const val FRAGMENT = """#version 300 es
        precision highp float;
        $UNIFORMS
        uniform sampler2D face, alpha, wrinkles, atlas;
        in vec2 uv0, uv1, eye, xy;
        in vec4 col;
        in vec3 n, nr;
        in float mask, front;
        flat in int mode;
        out vec4 result;
        float lit(vec3 v) { return 0.62 + 0.38 * pow(clamp(dot(v, vec3(-0.35, -0.45, 0.82)) * 0.5 + 0.5, 0.0, 1.0), 1.2); }
        void main() {
            float soft = max(fwidth(xy.y), 0.001);
            vec3 at = texture(atlas, uv1, -0.6).rgb;
            vec3 base = texture(face, uv0, -0.6).rgb;
            float hair = texture(alpha, uv0).r;
            vec2 t = uv0 * misc.x - 0.5 - wrinkle.xy, z = wrinkle.zw, all4 = z * vec2(4.0, 2.0);
            vec2 dx = dFdx(t) / all4, dy = dFdy(t) / all4;
            float a = 1.0;
            if (xy.y > clip.y) a = clamp((clip.z - distance(xy, clip.xy)) / soft + 0.5, 0.0, 1.0);
            if (a <= 0.0) discard;
            vec3 c;
            if (mode == 2) {
                c = at * col.a * w1.w;
            } else if (mode == 3 || mode == 4) {
                c = at * (1.0 - 0.35 * (1.0 - smoothstep(-1.15, -0.35, eye.y)));
                float g = 0.92 * (1.0 - smoothstep(0.11, 0.2, distance(eye, vec2(0.12, -0.42)))) + 0.5 * (1.0 - smoothstep(0.05, 0.1, distance(eye, vec2(-0.33, -0.36))));
                c = mix(c, vec3(1.0), clamp(g, 0.0, 1.0));
            } else {
                c = base;
                if (mode != 5) {
                    if (t.x > 0.5 && t.y > 0.5 && t.x < z.x - 1.5 && t.y < z.y - 1.5) {
                        float w[7] = float[7](w0.x, w0.y, w0.z, w0.w, w1.x, w1.y, w1.z);
                        for (int k = 0; k < 7; k++) if (w[k] > 0.004)
                            c += w[k] * 2.0 * (textureGrad(wrinkles, (t + 0.5 + z * vec2(float(k % 4), float(k / 4))) / all4, dx, dy).rgb - 128.0 / 255.0);
                    }
                    c = mix(c, at, mask * w1.z) * col.a;
                    if (mode == 0) c = mix(col.rgb, c, front);
                } else {
                    a *= hair * col.a;
                }
            }
            if (mode != 2 && mode != 5) c *= clamp(lit(normalize(nr)) / lit(normalize(n)), 0.75, 1.25);
            result = vec4(clamp(c, 0.0, 1.0) * a, a);
        }
    """
}
