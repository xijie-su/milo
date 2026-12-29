package com.phoneuse.helper

import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.os.SystemClock
import android.util.Log
import com.phoneuse.voice.FRAME
import com.phoneuse.voice.RATE
import com.phoneuse.voice.SpeechGate
import com.phoneuse.voice.loudness
import com.phoneuse.voice.openMicrophone
import com.phoneuse.voice.transcribe
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 麦克风开着，但平时不听内容：有人开口时只拿头一秒多去看是不是在叫它，不是就整句丢掉。
 * 叫了它，或正等着人说话（[attentive]），才把整句识别出来。没有人声时什么都不发出去。
 */
internal class Ears(private val listener: Listener) {
    interface Listener {
        /** 边说边出的字；[id] 每句不同，[startedAt] 是开口的时刻（elapsedRealtime）。 */
        fun soFar(id: Int, text: String, startedAt: Long)

        /** 没在等人说话时，听到了一句话的开头：是不是在叫它。 */
        suspend fun called(id: Int, head: String, startedAt: Long): Boolean
        suspend fun said(id: Int, text: String, startedAt: Long, pcm: ByteArray)
        fun unreachable()
    }

    /** 现在有多响，0 到 1。 */
    @Volatile
    var level = 0f
        private set

    /** 有人正在说话。 */
    @Volatile
    var talking = false
        private set

    /** 正等着人说话：不用喊名字，边说边识别。 */
    @Volatile
    var attentive = false

    /** 每句的编号；麦克风关了再开也接着数，否则新话会被当成处理过的旧话。 */
    private var id = 0

    // 别给识别加提示词：实测它会照着编出“米洛”“停下”，旁人说句“走吧”也能把它叫醒。

    /** 一直听到被取消为止；麦克风打不开就返回 false。 */
    suspend fun listen(): Boolean = coroutineScope {
        val record = openMicrophone(MediaRecorder.AudioSource.VOICE_COMMUNICATION) ?: return@coroutineScope false
        val echo = if (AcousticEchoCanceler.isAvailable()) AcousticEchoCanceler.create(record.audioSessionId)?.apply { enabled = true } else null
        val finished = Channel<Piece>(4, BufferOverflow.DROP_OLDEST)
        val scope: CoroutineScope = this
        launch {
            for ((id, pcm, startedAt, called) in finished) {
                if (called?.await() == false) continue
                val text = transcribe(pcm, com.phoneuse.i18n.Lang.speechTag, CalledName.hint())
                if (text == null) listener.unreachable() else listener.said(id, text, startedAt, pcm)
            }
        }
        Log.i(TAG, "ears open, echo canceller=${echo?.enabled}")
        try {
            withContext(Dispatchers.IO) { read(record, scope, finished) }
            false
        } finally {
            level = 0f
            talking = false
            Log.i(TAG, "ears closed, silenced=${record.activeRecordingConfiguration?.isClientSilenced}")
            echo?.release()
            runCatching { record.stop() }
            record.release()
            coroutineContext.cancelChildren()
        }
    }

    private suspend fun read(record: android.media.AudioRecord, scope: CoroutineScope, finished: Channel<Piece>) {
        val frame = ShortArray(FRAME)
        val pieces = Utterances()
        var live: Job? = null
        var open = false
        var called: Deferred<Boolean>? = null
        while (currentCoroutineContext().isActive) {
            val n = record.read(frame, 0, FRAME)
            if (n <= 0) return
            val bytes = ByteBuffer.allocate(n * 2).order(ByteOrder.LITTLE_ENDIAN).also { it.asShortBuffer().put(frame, 0, n) }.array()
            val db = loudness(frame, n)
            level = ((db + 55f) / 40f).coerceIn(0f, 1f)
            if (!pieces.talking) {
                open = attentive
                called = null
            }
            val piece = pieces.frame(bytes, db)
            talking = pieces.talking
            if (called?.isCompleted == true && called?.isCancelled == false && !called!!.getCompleted()) {
                pieces.ignore()
                called = null
                continue
            }
            if (piece != null) {
                live?.cancel()
                Log.i(TAG, "ears piece ${piece.size / 32}ms voice=${pieces.lastLevel.toInt()}dB room=${pieces.floor.toInt()}dB")
                // 隔着屋子的说话声不送去识别。
                if (pieces.lastLevel > FAR_DB) finished.trySend(Piece(id++, piece, SystemClock.elapsedRealtime() - pieces.startedAgoMs, called))
            } else if (!open && called == null) {
                if (!pieces.headReady()) continue
                val head = pieces.soFar()
                val current = id
                val startedAt = SystemClock.elapsedRealtime() - pieces.startedAgoMs
                called = scope.async {
                    val text = transcribe(head, com.phoneuse.i18n.Lang.speechTag, CalledName.hint())
                    if (text == null) listener.unreachable()
                    !text.isNullOrBlank() && listener.called(current, text, startedAt)
                }
            } else if (live?.isActive != true && (open || called?.isCompleted == true) && pieces.dueForGlance()) {
                val now = pieces.soFar()
                val current = id
                val startedAt = SystemClock.elapsedRealtime() - pieces.startedAgoMs
                live = scope.launch {
                    val text = transcribe(now, com.phoneuse.i18n.Lang.speechTag, CalledName.hint())
                    if (!text.isNullOrBlank()) listener.soFar(current, text, startedAt)
                }
            }
        }
    }

    /** [called]：开头是不是在叫它；null 表示不用问，或者话太短、整句一起看。 */
    private data class Piece(val id: Int, val pcm: ByteArray, val startedAt: Long, val called: Deferred<Boolean>?)

    private companion object {
        const val TAG = "PhoneUse"
        const val FAR_DB = -47f
    }
}

/** 把没完没了的录音切成一句一句：停顿一下就算说完。 */
internal class Utterances(private val pauseMs: Long = 1_100, private val maxMs: Long = 20_000) {
    private val before = ArrayDeque<ByteArray>()
    private val sound = ByteArrayOutputStream()
    private var gate = SpeechGate(Long.MAX_VALUE, pauseMs)
    private var glancedMs = 0L

    val floor: Float get() = gate.floor
    val talking: Boolean get() = gate.heard && !ignoring

    /** 不是对它说的：扔掉，等说话的人稍一停顿就重新开始听。 */
    private var ignoring = false
    var lastLevel = -100f
        private set

    /** 这一句是多久以前开口的。 */
    var startedAgoMs = 0L
        private set

    /** 收下 30 毫秒声音；说完一句时返回这一句。 */
    fun frame(bytes: ByteArray, db: Float): ByteArray? {
        val was = gate.heard
        gate.frame(db)
        if (ignoring) {
            if (gate.elapsedMs - gate.voiceEndMs >= IGNORED_PAUSE_MS) restart()
            return null
        }
        if (!gate.heard) {
            before.addLast(bytes)
            if (before.size > KEPT) before.removeFirst()
            return null
        }
        if (!was) {
            before.forEach(sound::write)
            before.clear()
            glancedMs = gate.elapsedMs
        }
        sound.write(bytes)
        startedAgoMs = gate.elapsedMs - gate.voiceStartMs
        if (!gate.over && sound.size() < maxMs * BYTES_PER_MS) return null
        // 句尾只留一点安静。
        val quiet = ((gate.elapsedMs - gate.voiceEndMs - 300).coerceAtLeast(0) * BYTES_PER_MS).toInt()
        val piece = sound.toByteArray().let { it.copyOf((it.size - quiet).coerceAtLeast(0)) }
        lastLevel = gate.level
        restart()
        return piece
    }

    private fun restart() {
        gate = SpeechGate(Long.MAX_VALUE, pauseMs, gate.floor)
        sound.reset()
        ignoring = false
    }

    fun ignore() {
        if (gate.heard) ignoring = true
        sound.reset()
    }

    /** 够听出有没有喊名字了：说了一秒半，或者喊完停了一下。 */
    fun headReady(): Boolean =
        gate.heard && !ignoring && (gate.elapsedMs - gate.voiceStartMs >= HEAD_MS || gate.elapsedMs - gate.voiceEndMs >= IGNORED_PAUSE_MS)

    /** 又说了一会儿了，值得先识别看看。 */
    fun dueForGlance(): Boolean {
        if (!gate.heard || gate.elapsedMs - glancedMs < GLANCE_MS || gate.voiceEndMs <= glancedMs) return false
        glancedMs = gate.elapsedMs
        return true
    }

    fun soFar(): ByteArray = sound.toByteArray()

    private companion object {
        const val KEPT = 20
        const val GLANCE_MS = 600L
        const val HEAD_MS = 1_500L
        const val IGNORED_PAUSE_MS = 360L
        const val BYTES_PER_MS = RATE * 2 / 1_000
    }
}
