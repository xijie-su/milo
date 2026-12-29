package com.phoneuse.voice

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.util.Log
import java.nio.FloatBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/** 一个人的声音：192 个数，长度是 1；[seconds] 是从多长的话里听出来的。 */
internal class VoicePrint(val v: FloatArray, val seconds: Float)

/**
 * 是谁在说话。和电脑版同一个模型、同一套算法（mac/src/freefall/audio/speaker.py）：3D-Speaker 的 CAM++，Apache-2.0。
 * 只在手机上比，声音不存、不发出去。
 */
internal object Speaker {
    private const val LONGEST = 6 * RATE
    private const val BANDS = 80
    private var session: OrtSession? = null
    private var broken = false

    /** 听不出来时返回 null：话太短，或者这台机器跑不了，那就当谁说的都算。 */
    @Synchronized
    fun printOf(context: Context, pcm: ByteArray): VoicePrint? {
        if (broken) return null
        val (features, seconds) = features(pcm) ?: return null
        return try {
            val env = OrtEnvironment.getEnvironment()
            val run = session ?: env.createSession(
                context.assets.open("speaker.onnx").use { it.readBytes() },
                OrtSession.SessionOptions().apply { setIntraOpNumThreads(2) },
            ).also { session = it }
            OnnxTensor.createTensor(env, FloatBuffer.wrap(features), longArrayOf(1, features.size.toLong() / BANDS, BANDS.toLong())).use { x ->
                run.run(mapOf("x" to x)).use { out ->
                    @Suppress("UNCHECKED_CAST")
                    VoicePrint(unit((out[0].value as Array<FloatArray>)[0]), seconds)
                }
            }
        } catch (e: Throwable) { // 没有这种芯片的库时是 UnsatisfiedLinkError
            broken = true
            Log.w("PhoneUse", "no voice prints here: ${e.javaClass.simpleName}")
            null
        }
    }

    fun unit(v: FloatArray): FloatArray {
        val n = sqrt(v.sumOf { it.toDouble() * it }).toFloat()
        return FloatArray(v.size) { v[it] / n }
    }

    private val window = DoubleArray(400) { (0.5 - 0.5 * cos(2 * PI * it / 399)).pow(0.85) }

    /** 每 10 毫秒一行、每行 80 段的对数能量，减去各段的平均。 */
    fun features(pcm: ByteArray): Pair<FloatArray, Float>? {
        val all = DoubleArray(pcm.size / 2) { ((pcm[2 * it].toInt() and 0xff) or (pcm[2 * it + 1].toInt() shl 8)) / 32768.0 }
        // 停顿听不出是谁。
        val blocks = all.size / 320
        val level = DoubleArray(blocks) { b -> var sum = 0.0; for (i in b * 320 until (b + 1) * 320) sum += all[i] * all[i]; sqrt(sum / 320) }
        val floor = (level.maxOrNull() ?: return null) * 0.08
        val y = DoubleArray(min(LONGEST, level.count { it > floor } * 320))
        var n = 0
        for (b in 0 until blocks) if (level[b] > floor && n < y.size) { all.copyInto(y, n, b * 320, b * 320 + min(320, y.size - n)); n += 320 }
        if (y.size < 0.3 * RATE) return null
        val rows = (y.size - 400) / 160 + 1
        val out = FloatArray(rows * BANDS)
        val re = DoubleArray(512)
        val im = DoubleArray(512)
        for (r in 0 until rows) {
            val at = r * 160
            var mean = 0.0
            for (i in 0 until 400) mean += y[at + i]
            mean /= 400
            re.fill(0.0); im.fill(0.0)
            for (i in 0 until 400) {
                val now = y[at + i] - mean
                re[i] = (if (i == 0) now * 0.03 else now - 0.97 * (y[at + i - 1] - mean)) * window[i]
            }
            fft(re, im)
            for (b in 0 until BANDS) {
                var sum = 0.0
                for (k in bank[b].first) sum += (re[k] * re[k] + im[k] * im[k]) * bank[b].second[k - bank[b].first.first]
                out[r * BANDS + b] = ln(max(sum, 1.1920929e-7)).toFloat()
            }
        }
        for (b in 0 until BANDS) {
            var mean = 0.0
            for (r in 0 until rows) mean += out[r * BANDS + b]
            mean /= rows
            for (r in 0 until rows) out[r * BANDS + b] = (out[r * BANDS + b] - mean).toFloat()
        }
        return out to y.size / RATE.toFloat()
    }

    /** 每段用到哪几个频率、各占多少。 */
    private val bank: List<Pair<IntRange, DoubleArray>> = run {
        fun mel(f: Double) = 1127 * ln(1 + f / 700)
        val low = mel(20.0)
        val step = (mel(RATE / 2.0) - low) / (BANDS + 1)
        List(BANDS) { b ->
            val left = low + b * step
            val part = DoubleArray(256) { k -> mel(k * RATE / 512.0).let { max(0.0, min((it - left) / step, (left + 2 * step - it) / step)) } }
            val used = part.indices.filter { part[it] > 0 }
            val range = if (used.isEmpty()) IntRange.EMPTY else used.first()..used.last()
            range to range.map { part[it] }.toDoubleArray()
        }
    }

    private val turn = DoubleArray(512) { cos(2 * PI * it / 512) }

    private fun fft(re: DoubleArray, im: DoubleArray) {
        val n = re.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) { j = j xor bit; bit = bit shr 1 }
            j = j xor bit
            if (i < j) { re[i] = re[j].also { re[j] = re[i] }; im[i] = im[j].also { im[j] = im[i] } }
        }
        var size = 2
        while (size <= n) {
            val half = size / 2
            for (k in 0 until half) {
                val c = turn[k * (n / size)]
                val s = -turn[(k * (n / size) + 3 * n / 4) % n]
                var i = k
                while (i < n) {
                    val x = re[i + half] * c - im[i + half] * s
                    val y = re[i + half] * s + im[i + half] * c
                    re[i + half] = re[i] - x; im[i + half] = im[i] - y
                    re[i] += x; im[i] += y
                    i += size
                }
            }
            size *= 2
        }
    }
}

/** 正在跟它说话的那个人。 */
internal class Talker {
    private var sum: FloatArray? = null

    val known get() = sum != null

    /** 没得比的时候也算是。 */
    fun isSame(heard: VoicePrint?): Boolean = heard == null || sum == null || likeness(heard) >= if (heard.seconds >= 1.5f) 0.35f else 0.30f

    fun likeness(heard: VoicePrint): Float {
        val s = Speaker.unit(sum ?: return 1f)
        return s.indices.sumOf { (s[it] * heard.v[it]).toDouble() }.toFloat()
    }

    /** 同一个人多说一句就更有把握；谁喊了名字，从那时起就是谁。 */
    fun learn(heard: VoicePrint?, calling: Boolean = false) {
        heard ?: return
        val weight = min(heard.seconds, 3f)
        val old = sum.takeUnless { calling && !isSame(heard) }
        sum = FloatArray(heard.v.size) { heard.v[it] * weight + (old?.get(it) ?: 0f) }
    }

    fun forget() { sum = null }
}
