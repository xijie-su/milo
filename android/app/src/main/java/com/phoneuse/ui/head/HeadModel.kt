package com.phoneuse.ui.head

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.float
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.Inflater

/**
 * 一位秘书的三维头像（assets/secretaries/<人>.head），由 仓库里的 `heads/` 自己做出来，电脑版用同一个文件。
 * 四五十万个三角面；七种表情存成每个点的位移，在显卡上混合。
 */
class HeadModel private constructor(h: JsonObject, raw: ByteArray, private val sections: (String) -> ByteArray) {
    val size = h.getValue("size").jsonPrimitive.float
    val crop = h.floats("crop")
    val perPixel = h.getValue("q").jsonPrimitive.float
    val live = h.int("live")
    val tris = h.ints("tris")
    val eyeL = h.floats("eyeL")
    val eyeR = h.floats("eyeR")
    val iris = h.floats("irisRad")
    val pivot = h.floats("pivot")
    val wrinkle = h.floats("wrinkle")
    var points: ByteBuffer
        private set
    var morphs: ByteBuffer
        private set
    var index: ByteBuffer
        private set

    init {
        val verts = h.int("verts")
        val faces = tris.sum()
        require(raw.size == verts * (7 * 2 + 11) + live * 42 + faces * 12)
        val p = ByteArray(verts * STRIDE)
        val m = ByteArray(live * MORPH_STRIDE)
        val t = ByteArray(faces * 12)
        var at = 0

        // 两字节一列：先全部低字节、再全部高字节，差分后折成正数。
        fun col16(count: Int, out: ByteArray, from: Int, stride: Int) {
            var v = 0
            var o = from
            for (i in 0 until count) {
                val z = (raw[at + i].toInt() and 255) or ((raw[at + count + i].toInt() and 255) shl 8)
                v += (z ushr 1) xor -(z and 1)
                out[o] = v.toByte()
                out[o + 1] = (v shr 8).toByte()
                o += stride
            }
            at += count * 2
        }

        fun col8(count: Int, out: ByteArray, from: Int, stride: Int) {
            var v = 0
            var o = from
            for (i in 0 until count) {
                v += raw[at + i]
                out[o] = v.toByte()
                o += stride
            }
            at += count
        }
        for (k in intArrayOf(0, 2, 4, 12, 14, 16, 18)) col16(verts, p, k, STRIDE)
        for (k in 0 until 4) col8(verts, p, 8 + k, STRIDE)
        for (k in 0 until 7) col8(verts, p, 20 + k, STRIDE)
        for (k in 0 until 21) col16(live, m, k / 3 * 8 + k % 3 * 2, MORPH_STRIDE)
        val c = faces * 3
        var v = 0
        for (i in 0 until c) {
            val z = (raw[at + i].toInt() and 255) or ((raw[at + c + i].toInt() and 255) shl 8) or
                ((raw[at + 2 * c + i].toInt() and 255) shl 16) or ((raw[at + 3 * c + i].toInt() and 255) shl 24)
            v += (z ushr 1) xor -(z and 1)
            t[i * 4] = v.toByte()
            t[i * 4 + 1] = (v shr 8).toByte()
            t[i * 4 + 2] = (v shr 16).toByte()
            t[i * 4 + 3] = (v shr 24).toByte()
        }
        points = p.direct()
        morphs = m.direct()
        index = t.direct()
    }

    /** 已经上了显卡，内存里的这份（二十来兆）可以放掉了。 */
    fun forget() {
        points = ByteBuffer.allocate(0)
        morphs = points
        index = points
    }

    fun picture(name: String): Bitmap = sections(name).let { BitmapFactory.decodeByteArray(it, 0, it.size) }

    companion object {
        /** 每个点固定的部分 28 字节，会动的点另有 7×8 字节位移。 */
        const val STRIDE = 28
        const val MORPH_STRIDE = 56

        fun parse(d: ByteArray): HeadModel {
            require(d.size > 8 && String(d, 0, 4, Charsets.US_ASCII) == "TSH1")
            val n = ByteBuffer.wrap(d, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
            require(n > 0 && 8 + n < d.size)
            val h = Json.parseToJsonElement(String(d, 8, n, Charsets.UTF_8)).jsonObject
            val table = h.getValue("sections").jsonObject
            val section = { k: String ->
                val s = table.ints(k)
                d.copyOfRange(8 + n + s[0], 8 + n + s[0] + s[1])
            }
            val raw = ByteArray(h.int("raw"))
            val z = Inflater(true)
            z.setInput(section("mesh"))
            var got = 0
            while (got < raw.size) {
                val k = z.inflate(raw, got, raw.size - got)
                if (k == 0) break
                got += k
            }
            z.end()
            require(got == raw.size)
            return HeadModel(h, raw, section)
        }

        private fun ByteArray.direct(): ByteBuffer = ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder()).put(this).apply { flip() }

        private fun JsonObject.int(k: String): Int = getValue(k).jsonPrimitive.int

        private fun JsonObject.ints(k: String): IntArray = getValue(k).jsonArray.map { it.jsonPrimitive.int }.toIntArray()

        private fun JsonObject.floats(k: String): FloatArray = getValue(k).jsonArray.map { it.jsonPrimitive.float }.toFloatArray()
    }
}
