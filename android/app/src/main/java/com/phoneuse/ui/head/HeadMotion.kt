package com.phoneuse.ui.head

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.random.Random

/** 米洛这会儿的心情，决定表情和神态。 */
enum class HeadMood { IDLE, LISTENING, THINKING, WORKING, ASKING, DONE, ERROR, ASLEEP }

/** 头这一刻的样子。[w] 依次是张嘴、圆唇、咧嘴、微笑、惊讶、担心、闭眼，0..1；角度按度算（向右、向下、顺时针为正）。 */
class HeadPose(val w: FloatArray, val yaw: Float, val pitch: Float, val roll: Float, val gazeX: Float, val gazeY: Float)

/**
 * 让头活起来：心情变成表情，声音变成口型，再加眨眼、点头、眼神。和电脑版 `HeadMotion.swift` 是同一套数。
 * 每个量都是一根弹簧，朝目标去，不会突然跳。时间都是秒。
 */
class HeadMotion(private val mouth: (Double) -> MouthShape? = { MouthTrack.at(it) }, private val random: Random = Random.Default) {
    @Volatile var mood = HeadMood.IDLE

    @Volatile var speaking = false

    /** 想让它看哪儿：-1..1，右、下为正。 */
    @Volatile var lookX = 0.0

    @Volatile var lookY = 0.0

    /** 说的话高兴还是抱歉：-1..1。 */
    @Volatile var tone = 0.0

    /** 系统关了动画：只留口型、眨眼和表情。 */
    @Volatile var calm = false

    private val x = DoubleArray(12)
    private val v = DoubleArray(12)
    private var last = Double.NaN
    private var shown: HeadMood? = null
    private var since = 0.0
    private var blinkAt = Double.NaN
    private var blinkFrom = Double.NaN
    private var again = false
    private var glanceAt = Double.NaN
    private var glanceEnd = 0.0
    private var glanceX = 0.0
    private var glanceY = 0.0
    private var dartX = 0.0
    private var dartY = 0.0
    private var dartAt = 0.0
    private var energy = 0.0

    /** 全都停稳了。 */
    var resting = false
        private set

    /** 下一次非动不可的时刻；在那之前没有别的事就不用画。 */
    val wake: Double get() = when {
        mood == HeadMood.ASLEEP -> Double.MAX_VALUE
        calm || glanceAt.isNaN() -> blinkAt
        else -> min(blinkAt, glanceAt)
    }

    /** 回到正脸、闭嘴、睁眼，从这儿重新动起来。 */
    fun fresh() {
        x.fill(0.0)
        v.fill(0.0)
        last = Double.NaN
        blinkAt = Double.NaN
        blinkFrom = Double.NaN
        glanceAt = Double.NaN
        glanceEnd = 0.0
        energy = 0.0
    }

    fun step(now: Double): HeadPose {
        val dt = if (last.isNaN()) 0.0 else (now - last).coerceIn(0.0, 0.05)
        last = now
        val mood = mood
        if (shown != mood) {
            shown = mood
            since = now
        }
        val age = now - since
        val g = DoubleArray(12)
        fun set(vararg p: Pair<Int, Double>) = p.forEach { g[it.first] = it.second }
        when (mood) {
            HeadMood.IDLE -> set(3 to 0.1)
            HeadMood.LISTENING -> set(3 to 0.16, 4 to 0.1, 8 to 2.0, 9 to 3.5)
            HeadMood.THINKING -> set(5 to 0.2, 7 to -7.0, 8 to -2.0, 9 to -2.5, 10 to -11.0, 11 to -9.0)
            HeadMood.WORKING -> set(5 to 0.06, 8 to 2.0, 11 to 3.0)
            HeadMood.ASKING -> set(3 to 0.14, 4 to 0.34, 8 to 1.5, 9 to 4.0)
            HeadMood.DONE -> set(3 to 0.8, 8 to if (age < 0.22) 9.0 else if (age < 0.5) -1.0 else 0.0)
            HeadMood.ERROR -> set(5 to 0.75, 8 to 5.0, 9 to -2.0)
            HeadMood.ASLEEP -> set(6 to 1.0, 8 to 5.0)
        }

        // 说话：口型跟声音走；没有声音数据就按说话的快慢编一个。
        var m = MouthShape.SHUT
        val speaking = speaking
        if (speaking) {
            m = mouth(now + 0.03) ?: babble(now)
            energy += ((m.a + 0.6 * m.o + 0.5 * m.e) - energy) * min(1.0, dt * 8)
            g[3] = g[3] * 0.6 + max(0.0, 0.16 + 0.45 * tone)
            g[5] = g[5] * 0.6 + max(0.0, -0.6 * tone)
            g[4] += 0.16 * max(0.0, energy - 0.3)
            if (!calm) {
                g[7] += 3.4 * sin(now * 0.9) + 1.6 * sin(now * 2.17 + 1)
                g[8] += 5 * (energy - 0.28) + 1.2 * sin(now * 1.43)
                g[9] += 1.8 * sin(now * 0.71 + 2)
            }
            // 笑着也能把“喔”“鱼”说圆
            g[3] *= 1 - 0.6 * min(1.0, m.o)
        } else {
            energy = 0.0
        }
        g[0] = m.a
        g[1] = m.o
        g[2] = m.e

        if (mood != HeadMood.ASLEEP && !calm) {
            // 眼睛先看过去，头再跟一点
            g[10] += 15 * lookX
            g[11] += 8 * lookY
            g[7] += 7 * lookX
            g[8] += 4 * lookY
            // 闲着偶尔瞟一眼别处
            if (glanceAt.isNaN()) glanceAt = now + random.nextDouble(3.0, 7.0)
            if (now >= glanceAt) {
                glanceX = random.nextDouble(-1.0, 1.0)
                glanceY = random.nextDouble(-0.6, 0.5)
                glanceEnd = now + random.nextDouble(0.9, 1.8)
                glanceAt = now + random.nextDouble(6.0, 12.0)
            }
            if (now < glanceEnd && mood == HeadMood.IDLE && !speaking) {
                g[10] += 9 * glanceX
                g[7] += 4 * glanceX
                g[8] += 3 * glanceY
            }
            // 说话、听话时眼珠有小小的跳动，不会直勾勾的
            if (speaking || mood == HeadMood.LISTENING || mood == HeadMood.THINKING) {
                if (now >= dartAt) {
                    dartX = random.nextDouble(-2.6, 2.6)
                    dartY = random.nextDouble(-1.4, 1.4)
                    dartAt = now + random.nextDouble(0.7, 2.2)
                }
                g[10] += dartX
                g[11] += dartY
            }
        }

        // 眨眼：合得快、睁得慢，偶尔连眨两下
        if (blinkAt.isNaN()) blinkAt = now + random.nextDouble(1.0, 3.0)
        if (mood != HeadMood.ASLEEP && now >= blinkAt) {
            blinkFrom = now
            again = !again
            blinkAt = now + if (again && random.nextDouble() < 0.2) 0.34 else random.nextDouble(2.4, 6.0)
        }
        if (!blinkFrom.isNaN()) {
            val a = now - blinkFrom
            if (a < 0.11) g[6] = 1.0 else if (a > 0.4) blinkFrom = Double.NaN
        }

        var still = true
        for (i in x.indices) {
            // 眼皮抬起来比合上慢
            val w = if (i == 6 && g[6] < x[6]) 24.0 else SPEED[i]
            var left = dt
            while (left > 1e-6) { // 小步走，弹簧硬也不会抖
                val h = min(left, 0.006)
                v[i] += (w * w * (g[i] - x[i]) - 2 * w * v[i]) * h
                x[i] += v[i] * h
                left -= h
            }
            if (abs(v[i]) > (if (i < 7) 0.004 else 0.05) || abs(g[i] - x[i]) > (if (i < 7) 0.003 else 0.04)) still = false
        }
        resting = still && !speaking && blinkFrom.isNaN() && now >= glanceEnd
        fun at(i: Int, most: Double) = x[i].coerceIn(-most, most).toFloat()
        return HeadPose(FloatArray(7) { x[it].coerceIn(0.0, 1.1).toFloat() }, at(7, 17.0), at(8, 12.0), at(9, 90.0), at(10, 20.0), at(11, 11.0))
    }

    companion object {
        /** 依次是七种表情、左右转、点头、歪头、眼珠左右、上下。 */
        private val SPEED = doubleArrayOf(30.0, 30.0, 30.0, 7.0, 9.0, 7.0, 60.0, 5.0, 6.0, 4.5, 20.0, 20.0)

        /** 没有声音数据时编的口型：一秒四五个字，一字一个样，字间合一合。 */
        fun babble(t: Double): MouthShape {
            val beat = t * 4.6
            val k = floor(beat).toLong()
            val r = Random(k)
            val pick = r.nextDouble()
            val g = sin(PI * (beat - k)) * (0.55 + 0.45 * r.nextDouble())
            val s = when {
                pick < 0.4 -> MouthShape(0.7, 0.0, 0.1)
                pick < 0.62 -> MouthShape(0.1, 0.8, 0.0)
                pick < 0.85 -> MouthShape(0.12, 0.0, 0.65)
                else -> MouthShape(0.35, 0.2, 0.2)
            }
            return MouthShape(s.a * g, s.o * g, s.e * g)
        }

        private val SORRY = listOf("抱歉", "对不起", "失败", "没成功", "没找到", "找不到", "打不开", "出错", "不行", "没能", "sorry", "failed", "couldn't", "can't", "ごめん", "申し訳", "すみません", "できません", "失敗", "죄송", "미안", "못했", "실패", "lo siento", "no pude", "no he podido", "falló", "désolé", "je n'ai pas pu", "échec", "tut mir leid", "leider", "konnte nicht", "fehlgeschlagen", "извини", "к сожалению", "не удалось", "не смог")
        private val GLAD = listOf("好了", "完成", "搞定", "成功", "你好", "早上好", "晚上好", "谢谢", "不客气", "恭喜", "太好", "哈哈", "！", "done", "great", "hello", "good morning", "thank", "できました", "完了", "こんにちは", "ありがとう", "おはよう", "됐어요", "했어요", "안녕", "고마", "listo", "hecho", "hola", "gracias", "buenos días", "c'est fait", "bonjour", "merci", "parfait", "fertig", "erledigt", "hallo", "danke", "guten morgen", "готово", "сделано", "привет", "спасибо")

        /** 这句话该笑着说还是抱歉地说。 */
        fun toneOf(text: String): Double = when {
            SORRY.any { text.contains(it, ignoreCase = true) } -> -0.8
            GLAD.any { text.contains(it, ignoreCase = true) } -> 0.8
            else -> 0.1
        }
    }
}

/** 按行排的 3×3 转动，和 preview.py 的 R 一样。 */
internal fun turn(yaw: Float, pitch: Float, roll: Float): FloatArray {
    fun c(d: Float) = cos(Math.toRadians(d.toDouble())).toFloat()
    fun s(d: Float) = sin(Math.toRadians(d.toDouble())).toFloat()
    val y = floatArrayOf(c(yaw), 0f, s(yaw), 0f, 1f, 0f, -s(yaw), 0f, c(yaw))
    val p = floatArrayOf(1f, 0f, 0f, 0f, c(pitch), s(pitch), 0f, -s(pitch), c(pitch))
    val r = floatArrayOf(c(roll), -s(roll), 0f, s(roll), c(roll), 0f, 0f, 0f, 1f)
    fun mul(a: FloatArray, b: FloatArray) = FloatArray(9) { i -> (0..2).sumOf { (a[i / 3 * 3 + it] * b[it * 3 + i % 3]).toDouble() }.toFloat() }
    return mul(mul(r, p), y)
}
