package com.phoneuse.ui.head

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** 嘴这一刻的样子：张开、圆唇、咧开，各 0..1。 */
data class MouthShape(val a: Double, val o: Double, val e: Double) {
    companion object {
        val SHUT = MouthShape(0.0, 0.0, 0.0)
    }
}

/**
 * 从念出来的声音里听出元音，算出每一刻的口型。什么声音、什么语言都行，不用知道念的是什么字。
 * 判断用的几百个数是拿自己的语音合成念元音练出来的（`heads/voice/train.py`），和电脑版 `MouthTrack.swift` 一样。
 *
 * 系统先把声音合成出来交给我们（[feed]），真正响起来的时候再说一声（[started]），所以口型先按“从头算第几秒”存着。
 */
object MouthTrack {
    private const val RATE = 16_000.0
    private const val SIZE = 512
    private const val HOP = 320

    private class Line(val rate: Double) {
        val shapes = ArrayList<MouthShape>()
        var left = FloatArray(0)
        var phase = 0.0
        var sum = 0f
        var count = 0
        var from = Double.NaN
    }

    private val lines = LinkedHashMap<String, Line>()
    private var peak = 0.02f

    @Synchronized
    fun begin(id: String, rate: Int) {
        while (lines.size > 6) lines.remove(lines.keys.first())
        lines[id] = Line(rate.toDouble())
    }

    /** 16 位小端单声道。 */
    @Synchronized
    fun feed(id: String, pcm: ByteArray) {
        val l = lines[id] ?: return
        val step = RATE / l.rate
        val got = FloatArray(l.left.size + (pcm.size / 2 * step).toInt() + 2)
        l.left.copyInto(got)
        var n = l.left.size
        for (i in 0 until pcm.size / 2) {
            l.sum += ((pcm[2 * i].toInt() and 255) or (pcm[2 * i + 1].toInt() shl 8)) / 32768f
            l.count++
            l.phase += step
            if (l.phase >= 1) {
                got[n++] = l.sum / l.count
                l.sum = 0f
                l.count = 0
                l.phase -= 1
            }
        }
        var i = 0
        while (i + SIZE <= n) {
            l.shapes += shape(got.copyOfRange(i, i + SIZE))
            i += HOP
        }
        l.left = got.copyOfRange(i, n)
    }

    /** 这一句开始响了，[now] 秒。 */
    @Synchronized
    fun started(id: String, now: Double) {
        lines[id]?.from = now
        // 前面的都念完了
        lines.keys.takeWhile { it != id }.forEach(lines::remove)
    }

    @Synchronized
    fun clear() = lines.clear()

    /** 这一刻的口型；没有声音在放就是 null。 */
    @Synchronized
    fun at(now: Double): MouthShape? {
        val l = lines.values.firstOrNull { !it.from.isNaN() } ?: return null
        val k = ((now - l.from) * RATE - SIZE / 2) / HOP
        if (l.shapes.isEmpty()) return null
        return if (k < 0 || k >= l.shapes.size + 6) MouthShape.SHUT else l.shapes[min(k.toInt(), l.shapes.size - 1)]
    }

    internal fun shape(x: FloatArray): MouthShape {
        var power = 0f
        for (v in x) power += v * v
        val loud = sqrt(power / x.size)
        peak = max(loud, max(peak * 0.9985f, 0.02f))
        val open = ((loud / peak - 0.07f) / 0.5f).coerceIn(0f, 1f)
        if (open <= 0) return MouthShape.SHUT
        val e = bands(x)
        val mean = e.average().toFloat()
        for (i in e.indices) e[i] -= mean
        // 嘶嘶的辅音：牙关合着，嘴微微咧开。
        val hiss = e.takeLast(4).average() - e.take(4).average()
        if (hiss > 1.5) return MouthShape(0.03, 0.0, 0.3 * min(1f, open * 1.5f))
        val p = BIAS.copyOf()
        for (i in e.indices) for (k in p.indices) p[k] += e[i] * WEIGHTS[i][k]
        val top = p.max()
        for (k in p.indices) p[k] = exp(p[k] - top)
        val all = p.sum()
        val g = open.toDouble().pow(0.7)
        fun mix(c: Int) = p.indices.sumOf { (p[it] / all * SHAPES[it][c]).toDouble() } * g
        return MouthShape(min(0.9, mix(0) * 1.25), min(1.0, mix(1) * 1.35), min(0.9, mix(2) * 1.1))
    }

    /** 18 段对数能量。 */
    internal fun bands(x: FloatArray): FloatArray {
        val re = FloatArray(SIZE) { x[it] * WINDOW[it] }
        val im = FloatArray(SIZE)
        fft(re, im)
        return FloatArray(FILTERS.size) { i ->
            var s = 1e-6f
            for ((k, w) in FILTERS[i]) s += (re[k] * re[k] + im[k] * im[k]) * w
            ln(s)
        }
    }

    private fun fft(re: FloatArray, im: FloatArray) {
        val n = re.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                re[i] = re[j].also { re[j] = re[i] }
                im[i] = im[j].also { im[j] = im[i] }
            }
        }
        var len = 2
        while (len <= n) {
            for (k in 0 until len / 2) {
                val a = -2 * PI * k / len
                val c = cos(a).toFloat()
                val s = sin(a).toFloat()
                var p = k
                while (p < n) {
                    val q = p + len / 2
                    val u = re[q] * c - im[q] * s
                    val v = re[q] * s + im[q] * c
                    re[q] = re[p] - u
                    im[q] = im[p] - v
                    re[p] += u
                    im[p] += v
                    p += len
                }
            }
            len = len shl 1
        }
    }

    // 练出来的数（train.py 写的，别手改）。元音依次是 a o e i u v ei n。
    private val EDGES = floatArrayOf(120f, 222.59f, 338.01f, 467.87f, 613.98f, 778.36f, 963.32f, 1171.41f, 1405.53f, 1668.95f, 1965.32f, 2298.77f, 2673.93f, 3096.03f, 3570.94f, 4105.26f, 4706.42f, 5382.8f, 6143.8f, 7000f)
    private val BIAS = floatArrayOf(0.6752f, -1.357f, 1.4219f, 1.4687f, -1.2027f, -0.1163f, 1.9807f, -2.8704f)
    private val WEIGHTS = arrayOf(
        floatArrayOf(0.2181f, -0.1348f, -0.0948f, 0.0185f, -0.0659f, -0.0448f, -0.1169f, 0.2206f),
        floatArrayOf(-0.2064f, -0.0016f, -0.052f, 0.209f, 0.5184f, 0.188f, -0.5638f, -0.0917f),
        floatArrayOf(-0.7081f, 0.203f, 0.4015f, -0.0142f, -0.1036f, -0.0057f, 0.408f, -0.1809f),
        floatArrayOf(0.1592f, 0.0329f, 0.367f, -0.2075f, -0.0152f, -0.2806f, 0.2008f, -0.2566f),
        floatArrayOf(0.0426f, 0.2803f, -0.5992f, -0.1303f, 0.3912f, -0.1282f, 0.1155f, 0.0281f),
        floatArrayOf(0.0573f, 0.369f, -0.3764f, 0.0871f, -0.1313f, -0.2766f, -0.1127f, 0.3835f),
        floatArrayOf(0.3917f, 0.294f, 0.6649f, -0.2453f, 0.0025f, -0.1358f, -0.6022f, -0.3697f),
        floatArrayOf(0.2456f, -0.277f, 0.3954f, 0.0648f, -0.0472f, -0.4135f, 0.0552f, -0.0233f),
        floatArrayOf(-0.1f, -0.3904f, 0.1883f, -0.3944f, -0.3265f, 0.2866f, 0.2151f, 0.5212f),
        floatArrayOf(0.026f, -0.1777f, -0.4803f, 0.2846f, 0.037f, 0.251f, 0.127f, -0.0676f),
        floatArrayOf(-0.0454f, -0.2779f, -0.3252f, -0.1412f, -0.114f, 0.5444f, 0.2383f, 0.121f),
        floatArrayOf(-0.3655f, -0.2644f, 0.0657f, -0.0424f, -0.5047f, 0.4254f, 0.3508f, 0.335f),
        floatArrayOf(0.5607f, -0.0307f, 0.2173f, -0.0198f, 0.0537f, -0.467f, -0.223f, -0.0912f),
        floatArrayOf(-0.28f, 0.0462f, 0.1945f, 0.7816f, -0.2028f, -0.3442f, 0.5168f, -0.7121f),
        floatArrayOf(0.1305f, 0.0905f, -0.0056f, 0.0832f, -0.1379f, 0.147f, 0.0714f, -0.3792f),
        floatArrayOf(-0.08f, -0.0621f, 0.2731f, 0.3493f, 0.2809f, -0.0204f, 0.0493f, -0.7901f),
        floatArrayOf(-0.292f, 0.1765f, 0.0679f, -0.1394f, -0.1415f, 0.0925f, -0.2837f, 0.5197f),
        floatArrayOf(0.0195f, 0.3211f, -0.0615f, -0.2976f, 0.354f, -0.4491f, -0.1945f, 0.3081f),
    )

    /** 每个元音的张嘴、圆唇、咧嘴。 */
    private val SHAPES = arrayOf(floatArrayOf(0.8f, 0f, 0.05f), floatArrayOf(0.18f, 0.7f, 0f), floatArrayOf(0.3f, 0.05f, 0.3f), floatArrayOf(0.06f, 0f, 0.75f), floatArrayOf(0.05f, 0.95f, 0f), floatArrayOf(0.04f, 0.8f, 0.1f), floatArrayOf(0.28f, 0f, 0.5f), floatArrayOf(0.1f, 0f, 0.1f))

    private val WINDOW = FloatArray(SIZE) { (0.5 - 0.5 * cos(2 * PI * it / SIZE)).toFloat() }
    private val FILTERS = List(EDGES.size - 2) { i ->
        (0..SIZE / 2).mapNotNull { k ->
            val f = (k * RATE / SIZE).toFloat()
            val w = min((f - EDGES[i]) / (EDGES[i + 1] - EDGES[i]), (EDGES[i + 2] - f) / (EDGES[i + 2] - EDGES[i + 1]))
            if (w > 0) k to w else null
        }
    }
}
