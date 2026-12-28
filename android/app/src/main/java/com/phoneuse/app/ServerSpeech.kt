package com.phoneuse.app

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.SystemClock
import com.phoneuse.ui.head.HeadGl
import com.phoneuse.ui.head.MouthTrack
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Call
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit

/** 用自己服务器上的声音念一段：边收边放，头像照着它对口型。一次一个，[stop] 之后马上没声。 */
internal class ServerSpeech(http: OkHttpClient, private val url: HttpUrl, private val key: String, private val voice: String) {
    // 第一口气等久一点（显卡可能正忙），开始出声以后就不会断那么久。
    private val http = http.newBuilder().connectTimeout(5, TimeUnit.SECONDS).readTimeout(12, TimeUnit.SECONDS).callTimeout(0, TimeUnit.SECONDS).build()

    @Volatile private var stopped = false
    @Volatile private var call: Call? = null
    @Volatile private var track: AudioTrack? = null

    fun stop() {
        stopped = true
        call?.cancel()
        runCatching { track?.pause(); track?.flush() }
    }

    /** 念完 [parts]。返回从第几段起没念成（全念了就是 parts.size）；[started] 在第一声响起时叫一次。 */
    fun play(parts: List<String>, id: String, started: () -> Unit): Int {
        for ((i, part) in parts.withIndex()) {
            if (stopped) return parts.size
            try {
                one(part, "$id-$i") { if (i == 0) started() }
            } catch (e: Exception) {
                return if (stopped) parts.size else i
            } finally {
                close()
            }
        }
        return parts.size
    }

    private fun one(text: String, id: String, started: () -> Unit) {
        val short = text.takeIf { it.length <= SHORT }?.let { "$url|$voice|$it" }
        short?.let { synchronized(kept) { kept[it] } }?.let { (rate, pcm) -> return sound(pcm.inputStream(), rate, id, null, started) }
        val body = buildJsonObject {
            put("model", "tts-1"); put("input", text); put("voice", voice); put("response_format", "pcm")
        }.toString().toRequestBody("application/json".toMediaType())
        val request = Request.Builder().url(url).post(body)
        if (key.isNotBlank()) request.header("Authorization", "Bearer $key")
        val c = http.newCall(request.build()).also { call = it }
        if (stopped) c.cancel()
        c.execute().use { r ->
            if (!r.isSuccessful) throw IOException("speech ${r.code}")
            val type = r.header("Content-Type").orEmpty().lowercase()
            if ("json" in type || "mpeg" in type || "ogg" in type || "html" in type) throw IOException("speech is not PCM")
            val rate = r.header("X-Sample-Rate")?.toIntOrNull()?.takeIf { it in 8_000..96_000 } ?: OPENAI_RATE
            val copy = if (short == null) null else java.io.ByteArrayOutputStream()
            sound(r.body.byteStream(), rate, id, copy, started)
            if (short != null && copy != null && !stopped && copy.size() in 2..KEEP_BYTES) synchronized(kept) { kept[short] = rate to copy.toByteArray() }
        }
    }

    private fun sound(input: InputStream, rate: Int, id: String, copy: java.io.ByteArrayOutputStream?, started: () -> Unit) {
        val buffer = ByteArray(rate / 25 * 2) // 40 毫秒
        val out = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(rate) // 半秒
            .build().also { track = it }
        MouthTrack.begin(id, rate)
        var written = 0L
        var first = true
        while (!stopped) {
            var n = fill(input, buffer)
            if (n < 2) break
            n -= n % 2
            var from = 0
            if (first && n > WAV_HEAD && String(buffer, 0, 4, Charsets.US_ASCII) == "RIFF") from = WAV_HEAD
            MouthTrack.feed(id, buffer.copyOfRange(from, n))
            copy?.takeIf { it.size() <= KEEP_BYTES }?.write(buffer, from, n - from)
            if (first) {
                first = false
                out.play()
                MouthTrack.started(id, HeadGl.seconds() + OUTPUT_DELAY)
                started()
            }
            val put = out.write(buffer, from, n - from)
            if (put <= 0) break
            written += put / 2
        }
        if (first && !stopped) throw IOException("no sound")
        // 写进去的都放完再收，不掐最后一个字。
        if (!stopped) runCatching { out.stop() }
        val end = SystemClock.elapsedRealtime() + 1_500
        while (!stopped && SystemClock.elapsedRealtime() < end && (out.playbackHeadPosition.toLong() and 0xFFFFFFFFL) < written) Thread.sleep(20)
    }

    private fun fill(input: InputStream, buffer: ByteArray): Int {
        var n = 0
        while (n < buffer.size) {
            val got = input.read(buffer, n, buffer.size - n)
            if (got < 0) break
            n += got
        }
        return n
    }

    private fun close() {
        call = null
        track?.let { t -> track = null; runCatching { t.release() } }
    }

    companion object {
        /** OpenAI 的 PCM 是 24 kHz，不另外说明。 */
        private const val OPENAI_RATE = 24_000
        private const val WAV_HEAD = 44
        private const val SHORT = 8
        private const val KEEP_BYTES = 400_000
        private val kept = object : LinkedHashMap<String, Pair<Int, ByteArray>>(16, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Pair<Int, ByteArray>>) = size > 16
        }
        private const val OUTPUT_DELAY = 0.08

        /** 一次送多少字：短了接缝多，长了一停就白等。 */
        const val PART = 600

        /** 在句子结束的地方切开。 */
        fun parts(text: String, max: Int = PART): List<String> {
            val out = ArrayList<String>()
            val now = StringBuilder()
            for (s in Regex("[^。！？!?；;\\n]+[。！？!?；;\\n]*|[。！？!?；;\\n]+").findAll(text).map { it.value }) {
                for (p in s.chunked(max)) {
                    if (now.isNotEmpty() && now.length + p.length > max) { out += now.toString(); now.clear() }
                    now.append(p)
                }
            }
            if (now.isNotBlank()) out += now.toString()
            return out.filter { it.isNotBlank() }
        }
    }
}
