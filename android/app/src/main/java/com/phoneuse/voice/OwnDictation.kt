package com.phoneuse.voice

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Bundle
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.SpeechRecognizer
import android.util.Log
import com.phoneuse.app.AppGraph
import com.phoneuse.app.CompatibleEndpoints
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import kotlin.math.log10
import kotlin.math.sqrt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** One microphone session, whoever does the recognising. */
internal interface Dictation {
    fun listen()

    /** Done: keep what was said. */
    fun stop()

    /** Cancel: nothing more is reported. */
    fun close()
}

/**
 * 自己录音，再交给自己的 Whisper 识别。
 *
 * 国行小米只有 com.xiaomi.mibrain.speech 一个识别服务，它在后台录音时会被 HyperOS 静音（录音记录里全是 silenced），
 * 所以永远"没听清"。这里由本程序在前台录音，边说边出字，说完再识别一次整句。
 */
internal class OwnDictation(private val start: VoiceStart, private val listener: RecognitionListener) : Dictation {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var done = false

    override fun listen() {
        scope.launch { run() }
    }

    override fun stop() {
        done = true
    }

    override fun close() {
        done = true
        scope.cancel()
    }

    private suspend fun run() {
        val sound = ByteArrayOutputStream()
        val gate = SpeechGate(start.waitSeconds * 1_000L, if (start.pauseSeconds == 0) SHORT_PAUSE_MS else PAUSE_MS)
        var live: Job? = null
        var failures = 0
        val record = openMicrophone(MediaRecorder.AudioSource.VOICE_RECOGNITION) ?: return listener.onError(SpeechRecognizer.ERROR_AUDIO)
        try {
            listener.onReadyForSpeech(null)
            val frame = ShortArray(FRAME)
            val bytes = ByteBuffer.allocate(FRAME * 2).order(ByteOrder.LITTLE_ENDIAN)
            var sent = 0L
            while (!done && !gate.over && SystemClock.uptimeMillis() < start.deadlineMs) {
                val n = withContext(Dispatchers.IO) { record.read(frame, 0, FRAME) }
                if (n <= 0) return listener.onError(SpeechRecognizer.ERROR_AUDIO)
                bytes.clear()
                bytes.asShortBuffer().put(frame, 0, n)
                sound.write(bytes.array(), 0, n * 2)
                val before = gate.heard
                val db = loudness(frame, n)
                gate.frame(db)
                if (gate.heard && !before) listener.onBeginningOfSpeech()
                listener.onRmsChanged((db + 60f) / 50f * 12f - 2f)
                if (gate.heard && gate.elapsedMs - sent >= LIVE_EVERY_MS && gate.voiceEndMs > sent && live?.isActive != true) {
                    sent = gate.elapsedMs
                    val soFar = clip(sound, gate)
                    live = scope.launch {
                        val text = transcribe(soFar, start.languageTag)
                        if (text == null) failures++ else failures = 0
                        if (!text.isNullOrBlank()) listener.onPartialResults(recognition(text))
                    }
                }
                // Say so while the user is still talking, not after a whole sentence is lost.
                if (failures >= 2) return listener.onError(SpeechRecognizer.ERROR_NETWORK)
            }
            Log.i(TAG, "own mic ${gate.elapsedMs}ms heard=${gate.heard} voice=${gate.level.toInt()}dB room=${gate.floor.toInt()}dB silenced=${record.activeRecordingConfiguration?.isClientSilenced}")
        } finally {
            runCatching { record.stop() }
            record.release()
        }
        live?.cancel()
        // Whisper invents subtitles for silence, so nothing is sent unless a voice was heard.
        if (!gate.heard) return listener.onError(SpeechRecognizer.ERROR_NO_MATCH)
        listener.onEndOfSpeech()
        val began = SystemClock.uptimeMillis()
        val text = transcribe(clip(sound, gate), start.languageTag)
        Log.i(TAG, "own mic final ${SystemClock.uptimeMillis() - began}ms ok=${text != null} chars=${text?.length}")
        when {
            text == null -> listener.onError(SpeechRecognizer.ERROR_NETWORK)
            text.isBlank() -> listener.onError(SpeechRecognizer.ERROR_NO_MATCH)
            else -> listener.onResults(recognition(text))
        }
    }

    private fun recognition(text: String) = Bundle().apply {
        putStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION, arrayListOf(text))
    }

    private companion object {
        const val TAG = "PhoneUse"
        const val SHORT_PAUSE_MS = 1_200L

        /** Not the setting's six seconds: in that long a silence the room's own noise gets written down too. */
        const val PAUSE_MS = 2_000L
        const val LIVE_EVERY_MS = 900L
    }
}

internal const val RATE = 16_000

/** 30 ms. */
internal const val FRAME = RATE * 30 / 1_000

private val client by lazy {
    AppGraph.http.newBuilder().connectTimeout(3, TimeUnit.SECONDS).callTimeout(10, TimeUnit.SECONDS).build()
}

/** Recording already; null when the microphone cannot be used. The permission was asked for before. */
@SuppressLint("MissingPermission")
internal fun openMicrophone(source: Int): AudioRecord? = try {
    val format = AudioFormat.Builder().setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_IN_MONO)
        .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build()
    // Not privacy sensitive: that would silence whatever another app records meanwhile, like a voice message.
    AudioRecord.Builder().setAudioSource(source).setAudioFormat(format).setBufferSizeInBytes(RATE * 4).setPrivacySensitive(false).build()
        .also { it.startRecording() }
} catch (e: RuntimeException) {
    Log.w("PhoneUse", "the microphone could not be opened", e)
    null
}

/** What the AI server's Whisper hears in [pcm], told [hint] beforehand; null when it could not be asked. */
internal suspend fun transcribe(pcm: ByteArray, languageTag: String, hint: String = ""): String? = withContext(Dispatchers.IO) {
    try {
        val (base, key) = AppGraph.settings.compatibleCredentials()
        val url = speechUrl(base) ?: return@withContext null
        val body = MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("model", "whisper-1")
            .addFormDataPart("response_format", "json")
            .addFormDataPart("language", languageTag.substringBefore('-'))
            .apply { if (hint.isNotEmpty()) addFormDataPart("prompt", hint) }
            .addFormDataPart("file", "speech.wav", wav(pcm).toRequestBody("audio/wav".toMediaType()))
            .build()
        val request = Request.Builder().url(url).post(body)
        if (key.isNotBlank() && url.startsWith("https")) request.header("Authorization", "Bearer $key")
        client.newCall(request.build()).execute().use { response ->
            if (!response.isSuccessful) return@use null
            Json.parseToJsonElement(response.body.string()).jsonObject["text"]?.jsonPrimitive?.content?.trim()
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Log.w("PhoneUse", "speech could not be sent: ${e.javaClass.simpleName}")
        null
    }
}

/** Where speech goes: Whisper forwarded to this phone when the AI is too, else the AI server's own address. */
internal fun speechUrl(base: String): String? = base.toHttpUrlOrNull()?.let {
    if (it.host in CompatibleEndpoints.CLEARTEXT_HOSTS) "http://127.0.0.1:8178/v1/audio/transcriptions" else it.resolve("audio/transcriptions")?.toString()
}

/** Loudness of a frame in dB below full scale. */
internal fun loudness(frame: ShortArray, n: Int): Float {
    var sum = 0.0
    for (i in 0 until n) sum += frame[i].toDouble() * frame[i]
    return (20 * log10(sqrt(sum / n) / 32768 + 1e-5)).toFloat()
}

/**
 * Decides from loudness when someone began speaking and when they finished. A voice is well above the background,
 * which is the quietest level lately: it drops at once and creeps up, so a steady noise stops counting as a voice.
 */
internal class SpeechGate(private val waitMs: Long, private val pauseMs: Long, floor: Float = -45f) {
    var elapsedMs = 0L
        private set
    var voiceStartMs = -1L
        private set
    var voiceEndMs = 0L
        private set
    var floor = floor
        private set

    /** How loud the speaker is: follows their loud syllables at once and fades slowly. */
    var level = -100f
        private set
    private var recent = 0

    val heard: Boolean get() = voiceStartMs >= 0
    val over: Boolean get() = if (heard) elapsedMs - voiceEndMs >= pauseMs else elapsedMs >= waitMs

    fun frame(db: Float) {
        elapsedMs += 30
        floor = if (db < floor) db.coerceAtLeast(-70f) else floor + 0.06f
        // Someone far away or a television is much quieter than the person holding the phone.
        val loud = db > floor + 9f && db > -55f && db > level - 18f
        recent = ((recent shl 1) or (if (loud) 1 else 0)) and 0xFF
        // Four loud frames out of eight: a click or a knock is shorter than that.
        if (loud && Integer.bitCount(recent) >= 4) {
            if (!heard) voiceStartMs = (elapsedMs - 240).coerceAtLeast(0)
            voiceEndMs = elapsedMs
            level = maxOf(db, level - 0.1f)
        }
    }
}

/** The part of the recording with the voice in it, and a little around it. */
internal fun clip(sound: ByteArrayOutputStream, gate: SpeechGate): ByteArray {
    val all = sound.toByteArray()
    val from = ((gate.voiceStartMs - 300).coerceAtLeast(0) * RATE / 1_000 * 2).toInt().coerceAtMost(all.size)
    val to = ((gate.voiceEndMs + 300) * RATE / 1_000 * 2).toInt().coerceIn(from, all.size)
    return all.copyOfRange(from, to)
}

internal fun wav(pcm: ByteArray): ByteArray = ByteBuffer.allocate(44 + pcm.size).order(ByteOrder.LITTLE_ENDIAN)
    .put("RIFF".toByteArray()).putInt(36 + pcm.size).put("WAVEfmt ".toByteArray()).putInt(16)
    .putShort(1).putShort(1).putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16)
    .put("data".toByteArray()).putInt(pcm.size).put(pcm).array()
