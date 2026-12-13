package com.vela.speak.vela

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

class MainActivity : FlutterActivity() {
    private var pcmPlayer: NativePcmStreamPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val player = NativePcmStreamPlayer()
        pcmPlayer = player
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.vela.speak.vela/pcm_player",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "unlock" -> {
                    player.ensureStarted()
                    result.success(true)
                }
                "write" -> {
                    val bytes = call.arguments as? ByteArray
                    if (bytes != null && bytes.isNotEmpty()) {
                        player.enqueue(bytes)
                    }
                    result.success(null)
                }
                "flush" -> {
                    result.success(null)
                }
                "interrupt" -> {
                    player.interrupt()
                    result.success(null)
                }
                "resetStats" -> {
                    player.resetStats()
                    result.success(null)
                }
                "stats" -> {
                    result.success(player.snapshotStats())
                }
                "dispose" -> {
                    player.dispose()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        pcmPlayer?.dispose()
        pcmPlayer = null
        super.onDestroy()
    }
}

private class NativePcmStreamPlayer {
    companion object {
        private const val SAMPLE_RATE = 24000
        private const val BYTES_PER_MS = 48 // 24000 Hz * 2 bytes / 1000 ms
    }

    private data class Chunk(val generation: Int, val pcm: ByteArray)

    private val queue = LinkedBlockingQueue<Chunk>()
    private val generation = AtomicInteger(0)
    private val queuedBytes = AtomicLong(0)
    private val running = AtomicBoolean(false)
    private val lock = Any()

    @Volatile private var audioTrack: AudioTrack? = null
    private var writerThread: Thread? = null

    // Telemetry counters for real-device latency & underrun verification
    @Volatile private var firstEnqueueElapsedMs = -1L
    @Volatile private var firstPlayElapsedMs = -1L
    @Volatile private var lastWriteCompleteElapsedMs = -1L
    @Volatile private var interruptToStoppedMs = -1L
    private val totalBytesWritten = AtomicLong(0)
    private val chunksWritten = AtomicInteger(0)
    private var baseUnderruns = 0
    private var baseHeadFrames = 0L

    fun ensureStarted() {
        synchronized(lock) {
            if (audioTrack == null) {
                val minBuf = AudioTrack.getMinBufferSize(
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                ).coerceAtLeast(4800)
                // ~400ms ring buffer absorbs mobile network jitter without causing startup lag.
                val bufferSize = maxOf(minBuf * 2, 19200)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
                val format = AudioFormat.Builder()
                    .setSampleRate(SAMPLE_RATE)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
                audioTrack = AudioTrack.Builder()
                    .setAudioAttributes(attrs)
                    .setAudioFormat(format)
                    .setBufferSizeInBytes(bufferSize)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()
            }
            if (!running.get()) {
                running.set(true)
                writerThread = Thread({ runWriterLoop() }, "VelaPcmWriter").apply {
                    priority = Thread.MAX_PRIORITY
                    isDaemon = true
                    start()
                }
            }
        }
    }

    fun enqueue(bytes: ByteArray) {
        ensureStarted()
        if (firstEnqueueElapsedMs < 0L) {
            firstEnqueueElapsedMs = SystemClock.elapsedRealtime()
        }
        val gen = generation.get()
        queuedBytes.addAndGet(bytes.size.toLong())
        queue.offer(Chunk(gen, bytes))
    }

    fun interrupt() {
        val started = SystemClock.elapsedRealtime()
        synchronized(lock) {
            invalidateQueueLocked()
            val track = audioTrack
            if (track != null && track.state == AudioTrack.STATE_INITIALIZED) {
                try {
                    if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                        track.pause()
                    }
                    track.flush()
                } catch (_: Throwable) {
                }
            }
        }
        interruptToStoppedMs = SystemClock.elapsedRealtime() - started
    }

    fun resetStats() {
        firstEnqueueElapsedMs = -1L
        firstPlayElapsedMs = -1L
        lastWriteCompleteElapsedMs = -1L
        interruptToStoppedMs = -1L
        totalBytesWritten.set(0)
        chunksWritten.set(0)
        synchronized(lock) {
            val track = audioTrack
            if (track != null && track.state == AudioTrack.STATE_INITIALIZED) {
                baseUnderruns = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) track.underrunCount else 0
                baseHeadFrames = track.playbackHeadPosition.toLong() and 0xFFFFFFFFL
            } else {
                baseUnderruns = 0
                baseHeadFrames = 0L
            }
        }
    }

    fun snapshotStats(): Map<String, Any> {
        var underruns = 0
        var playedMs = 0L
        var playState = 0
        synchronized(lock) {
            val track = audioTrack
            if (track != null && track.state == AudioTrack.STATE_INITIALIZED) {
                val rawUnderruns = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) track.underrunCount else 0
                underruns = (rawUnderruns - baseUnderruns).coerceAtLeast(0)
                val headFrames = (track.playbackHeadPosition.toLong() and 0xFFFFFFFFL) - baseHeadFrames
                playedMs = (headFrames.coerceAtLeast(0L) * 1000L) / SAMPLE_RATE
                playState = track.playState
            }
        }
        val writtenBytes = totalBytesWritten.get()
        val writtenMs = writtenBytes / BYTES_PER_MS
        val firstPlayDelay = if (firstEnqueueElapsedMs >= 0L && firstPlayElapsedMs >= 0L) {
            firstPlayElapsedMs - firstEnqueueElapsedMs
        } else {
            -1L
        }
        return mapOf(
            "engine" to "AndroidAudioTrack",
            "chunksWritten" to chunksWritten.get(),
            "writtenMs" to writtenMs,
            "playedMs" to playedMs,
            "queuedBytes" to queuedBytes.get(),
            "underrunCount" to underruns,
            "firstPacketToPlayingMs" to firstPlayDelay,
            "interruptToStoppedMs" to interruptToStoppedMs,
            "playState" to playState,
        )
    }

    private fun invalidateQueueLocked() {
        generation.incrementAndGet()
        queue.clear()
        queuedBytes.set(0)
    }

    private fun runWriterLoop() {
        while (running.get()) {
            val chunk = try {
                queue.take()
            } catch (_: InterruptedException) {
                break
            }
            try {
                val track = synchronized(lock) {
                    if (chunk.generation != generation.get()) return@synchronized null
                    val current = audioTrack ?: return@synchronized null
                    if (current.state != AudioTrack.STATE_INITIALIZED) return@synchronized null
                    if (current.playState != AudioTrack.PLAYSTATE_PLAYING) {
                        current.play()
                        if (firstPlayElapsedMs < 0L) {
                            firstPlayElapsedMs = SystemClock.elapsedRealtime()
                        }
                    }
                    current
                } ?: continue
                // Keep blocking writes outside the lock so pause() can interrupt them.
                var offset = 0
                while (offset < chunk.pcm.size && running.get() && chunk.generation == generation.get()) {
                    val written = track.write(
                        chunk.pcm,
                        offset,
                        chunk.pcm.size - offset,
                        AudioTrack.WRITE_BLOCKING,
                    )
                    if (written <= 0) break
                    offset += written
                    totalBytesWritten.addAndGet(written.toLong())
                }
                if (offset == chunk.pcm.size) {
                    chunksWritten.incrementAndGet()
                    lastWriteCompleteElapsedMs = SystemClock.elapsedRealtime()
                }
            } catch (_: Throwable) {
            } finally {
                synchronized(lock) {
                    // A paused write can return after the next queue has started.
                    if (chunk.generation == generation.get()) {
                        queuedBytes.addAndGet(-chunk.pcm.size.toLong())
                    }
                }
            }
        }
    }

    fun dispose() {
        running.set(false)
        writerThread?.interrupt()
        writerThread = null
        synchronized(lock) {
            invalidateQueueLocked()
            try {
                audioTrack?.stop()
                audioTrack?.release()
            } catch (_: Throwable) {
            }
            audioTrack = null
        }
    }
}
