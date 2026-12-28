package com.phoneuse.app

import android.content.Context
import android.media.AudioFormat
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import com.phoneuse.ui.head.HeadGl
import com.phoneuse.ui.head.HeadMotion
import com.phoneuse.ui.head.MouthTrack
import com.phoneuse.ui.theme.Secretary
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.Locale

/**
 * "소리 내어 읽기": replies read with the system text-to-speech, one at a time (a new one replaces the last).
 * The engine starts on first use; text asked for before it is ready is spoken once it is.
 */
object ReadAloud {
    private const val TAG = "ReadAloud"
    /** 说“开始响”到真从喇叭里出来，大约差这么多秒。 */
    private const val OUTPUT_DELAY = 0.08
    private const val UTTERANCE = "phoneuse-reply"

    private var tts: TextToSpeech? = null
    private var ready = false
    private class Pending(val text: String, val locale: Locale, val tone: VoiceTone)
    private var pending: Pending? = null

    /** Each reading's chunks share a number; only the last chunk's end clears [speaking]. */
    private var reading = 0

    @Volatile
    private var lastChunk: String? = null

    /** 正在念的话该笑着说还是抱歉地说（-1..1），头像的表情用。 */
    @Volatile
    var tone = 0.0
        private set

    private val _speaking = MutableStateFlow(false)

    /** True while a reply is being read; the chat's menu offers "읽기 멈추기" then. */
    val speaking: StateFlow<Boolean> = _speaking.asStateFlow()

    /** 设置里选的声音（[VoiceTone]）；AppGraph 跟着设置改它。 */
    @Volatile
    var voice: VoiceTone = VoiceTone.Secretary

    /** 正在用服务器的声音念；换一句、按停止都先把它停掉。 */
    private var remote: ServerSpeech? = null
    private val worker = java.util.concurrent.Executors.newCachedThreadPool { r -> Thread(r, "read-aloud").apply { isDaemon = true } }

    /** Reads [text] (Markdown marks dropped) in [language] (a BCP-47 tag; null = the device language), in [tone]. */
    @Synchronized
    fun speak(context: Context, text: String, language: String? = null, tone: VoiceTone = voice) {
        val plain = plain(text)
        if (plain.isBlank()) return
        val locale = language?.let { Locale.forLanguageTag(it) } ?: Locale.getDefault()
        val id = when (tone) {
            is VoiceTone.Server -> tone.id
            VoiceTone.Secretary -> VoiceTones.of(Secretary.now(context), VoiceTones.server.value)
            is VoiceTone.Phone -> null
        }
        if (id != null) onServer(context.applicationContext, plain, locale, id) else onPhone(context, plain, locale, tone)
    }

    /** 服务器的声音念；它不通就换手机自带的把剩下的念完，不会哑掉。 */
    private fun onServer(context: Context, plain: String, locale: Locale, id: String) {
        quiet()
        val me = ++reading
        tone = HeadMotion.toneOf(plain)
        worker.execute {
            val (base, key) = kotlinx.coroutines.runBlocking { AppGraph.settings.compatibleCredentials() }
            val parts = ServerSpeech.parts(plain)
            val url = VoiceTones.speechAddress(base)
            val done = if (url == null) 0 else {
                val speech = ServerSpeech(AppGraph.http, url, key, id)
                synchronized(this) {
                    if (reading != me) return@execute
                    remote = speech
                }
                speech.play(parts, "$UTTERANCE-$me") { _speaking.value = true }
            }
            synchronized(this) {
                if (reading != me) return@execute
                remote = null
                _speaking.value = false
                if (done < parts.size) {
                    Log.w(TAG, "the server's voice stopped at part $done of ${parts.size}")
                    onPhone(context, parts.drop(done).joinToString(""), locale, VoiceTone.Secretary)
                }
            }
        }
    }

    /** 停下正在响的，不管是哪边的。 */
    private fun quiet() {
        pending = null
        lastChunk = null
        reading++
        remote?.stop()
        remote = null
        tts?.stop()
        MouthTrack.clear()
        _speaking.value = false
    }

    /** 手机自带的几个 [locale] 声音的名字；引擎还没起来就先起来，下次再问。 */
    @Synchronized
    fun phoneVoices(context: Context, locale: Locale): List<String> {
        val engine = tts ?: return emptyList<String>().also { tts = TextToSpeech(context.applicationContext) { status -> onInit(context.applicationContext, status) } }
        if (!ready) return emptyList()
        return runCatching {
            engine.voices.orEmpty().filter { it.locale.language == locale.language && !it.isNetworkConnectionRequired && TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty() }
                .map { it.name }.sorted()
        }.getOrDefault(emptyList())
    }

    private fun onPhone(context: Context, plain: String, locale: Locale, tone: VoiceTone) {
        remote?.stop()
        remote = null
        val engine = tts
        if (engine == null) {
            pending = Pending(plain, locale, tone)
            tts = TextToSpeech(context.applicationContext) { status -> onInit(context.applicationContext, status) }
            return
        }
        if (!ready) {
            pending = Pending(plain, locale, tone)
            return
        }
        say(context, engine, plain, locale, tone)
    }

    @Synchronized
    fun stop() = quiet()

    @Synchronized
    private fun onInit(context: Context, status: Int) {
        val engine = tts ?: return
        if (status != TextToSpeech.SUCCESS) {
            Log.w(TAG, "text-to-speech unavailable ($status)")
            engine.shutdown()
            tts = null
            pending = null
            return
        }
        ready = true
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            // 声音先合成好交过来，响的时候再说一声：头像按这个对口型。
            override fun onBeginSynthesis(utteranceId: String?, sampleRateInHz: Int, audioFormat: Int, channelCount: Int) {
                if (utteranceId != null && audioFormat == AudioFormat.ENCODING_PCM_16BIT && channelCount == 1) MouthTrack.begin(utteranceId, sampleRateInHz)
            }

            override fun onAudioAvailable(utteranceId: String?, audio: ByteArray?) {
                if (utteranceId != null && audio != null) MouthTrack.feed(utteranceId, audio)
            }

            override fun onStart(utteranceId: String?) {
                if (utteranceId != null) MouthTrack.started(utteranceId, HeadGl.seconds() + OUTPUT_DELAY)
                _speaking.value = true
            }

            override fun onDone(utteranceId: String?) {
                if (utteranceId == lastChunk) _speaking.value = false
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                if (utteranceId == lastChunk) _speaking.value = false
            }

            override fun onStop(utteranceId: String?, interrupted: Boolean) {
                if (utteranceId == lastChunk) _speaking.value = false
            }
        })
        pending?.let { say(context, engine, it.text, it.locale, it.tone) }
        pending = null
    }

    private fun say(context: Context, engine: TextToSpeech, text: String, locale: Locale, choice: VoiceTone) {
        // 系统多半只有女声：跟着秘书时，男秘书把声调压低。
        val phone = choice as? VoiceTone.Phone ?: VoiceTone.Phone(if (Secretary.now(context).man) VoiceTone.LOW else 1f)
        engine.setPitch(phone.pitch)
        tone = HeadMotion.toneOf(text)
        MouthTrack.clear()
        if (engine.isLanguageAvailable(locale) >= TextToSpeech.LANG_AVAILABLE) engine.language = locale
        phone.name?.let { name -> runCatching { engine.voices?.firstOrNull { it.name == name && it.locale.language == locale.language }?.let { engine.voice = it } } }
        // Long answers go in pieces the engine accepts; the first flushes whatever was being read.
        val max = TextToSpeech.getMaxSpeechInputLength() - 1
        val parts = text.chunked(max)
        val id = ++reading
        lastChunk = "$UTTERANCE-$id-${parts.lastIndex}"
        parts.forEachIndexed { i, part ->
            engine.speak(part, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "$UTTERANCE-$id-$i")
        }
    }

    /** The reply as it should sound: no Markdown marks, links read by their text. */
    fun plain(markdown: String): String =
        markdown
            .replace(Regex("""```[\s\S]*?```"""), " ")
            .replace(Regex("""!?\[([^\]]*)]\((?:[^()]|\([^()]*\))*\)"""), "$1")
            .replace(Regex("""(?m)^\s{0,3}(#{1,6}\s+|>\s?|[-*+]\s+|\d+\.\s+)"""), "")
            .replace(Regex("""[*_`~|]"""), "")
            .replace(Regex("""[ \t]+"""), " ")
            .trim()
}
