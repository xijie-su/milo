package com.phoneuse.live

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import com.phoneuse.ui.head.HeadGl
import com.phoneuse.ui.head.MouthTrack
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow

/** Mono PCM16. Short non-blocking reads/writes keep cancellation independent of the audio driver. */
internal class LiveAudio {
    private val output = Channel<ByteArray>(128)
    @Volatile private var generation = 0

    fun enqueue(pcm: ByteArray) {
        check(output.trySend(pcm).isSuccess)
    }

    fun interrupt() {
        while (output.tryReceive().isSuccess) { /* discard queued speech */ }
        generation++
    }

    @SuppressLint("MissingPermission") // Checked by the microphone foreground service.
    suspend fun record(send: (ByteArray) -> Unit) = withContext(Dispatchers.IO) {
        val input = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val recorder = AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 16000, input, encoding,
            maxOf(6400, AudioRecord.getMinBufferSize(16000, input, encoding)))
        var echo: AcousticEchoCanceler? = null
        try {
            if (AcousticEchoCanceler.isAvailable()) {
                echo = AcousticEchoCanceler.create(recorder.audioSessionId)
                echo?.enabled = true
            }
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            val chunk = ByteArray(1280)
            while (isActive) {
                val n = recorder.read(chunk, 0, chunk.size, AudioRecord.READ_NON_BLOCKING)
                check(n >= 0)
                if (n > 0) send(chunk.copyOf(n))
                delay(20)
            }
        } finally {
            echo?.release()
            recorder.release()
        }
    }

    suspend fun playback() = withContext(Dispatchers.IO) {
        val track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(24000).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(maxOf(9600, AudioTrack.getMinBufferSize(24000,
                AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT))).build()
        try {
            var playing = generation
            var written = 0L
            var line = 0
            track.play()
            while (isActive) {
                if (playing != generation) {
                    track.pause()
                    track.flush()
                    track.play()
                    playing = generation
                    written = 0
                    hush()
                }
                val pcm = output.tryReceive().getOrNull()
                if (pcm == null) {
                    // 写进去的都响完了，这句话就说完了。
                    if (speaking.value && (track.playbackHeadPosition.toLong() and 0xffffffffL) >= written) hush()
                    delay(10)
                    continue
                }
                // 头像按声音对口型。
                if (!speaking.value) {
                    MouthTrack.begin("live${++line}", 24000)
                    MouthTrack.started("live$line", HeadGl.seconds() + 0.1)
                    speaking.value = true
                }
                MouthTrack.feed("live$line", pcm)
                written += pcm.size / 2
                var offset = 0
                while (isActive && offset < pcm.size && playing == generation) {
                    val n = track.write(pcm, offset, pcm.size - offset, AudioTrack.WRITE_NON_BLOCKING)
                    check(n >= 0)
                    offset += n
                    if (n == 0) delay(8)
                }
            }
        } finally {
            hush()
            track.release()
        }
    }

    private fun hush() {
        if (speaking.value) MouthTrack.clear()
        speaking.value = false
    }

    companion object {
        /** 实时对话正在出声。 */
        val speaking = MutableStateFlow(false)
    }
}
