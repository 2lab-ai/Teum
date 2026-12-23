package ai.twolab.teum

import android.media.*
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File
import kotlin.concurrent.thread

/** One owner for the microphone. The activity may detach while this worker keeps writing. */
internal class CaptureAudio(
    private val file: File,
    private val journal: File,
    private val feed: (ByteArray, Int) -> Unit,
    private val progress: (Float, Long, CaptureIssue?) -> Unit,
    private val finished: (seconds: Double, issue: CaptureIssue?, interrupted: Boolean) -> Unit
) {
    private val main = Handler(Looper.getMainLooper())
    @Volatile var paused = false
    @Volatile var closing = false

    fun start() {
        thread(name = "teum-recording") {
            val meter = CaptureMeter()
            var interrupted = false
            val usable = runCatching {
                val minimum = AudioRecord.getMinBufferSize(CAPTURE_RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT)
                check(minimum > 0)
                val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_IN_MONO).setSampleRate(CAPTURE_RATE).build()
                val mic = AudioRecord.Builder().setAudioSource(MediaRecorder.AudioSource.MIC)
                    .setAudioFormat(format).setBufferSizeInBytes(maxOf(minimum * 2, CAPTURE_RATE)).build()
                try {
                    check(mic.state == AudioRecord.STATE_INITIALIZED)
                    AacWriter().use { writer ->
                        writer.start(file, journal)
                        try {
                            record(mic, writer, meter)
                        } catch (_: Exception) {
                            // A dropped route can end a valid recording. Finalize the captured prefix.
                            interrupted = true
                        } finally {
                            if (mic.recordingState == AudioRecord.RECORDSTATE_RECORDING) runCatching { mic.stop() }
                        }
                        writer.finish(meter.micros)
                    }
                } finally { mic.release() }
            }.isSuccess
            // AAC priming and padding can move a clip across a second boundary.
            val millis = if (usable) voiceDuration(meter.micros / 1_000_000.0, encodedDuration(file)) else 0L
            main.post { finished(millis / 1000.0, meter.issue, interrupted) }
        }
    }

    private fun record(mic: AudioRecord, writer: AacWriter, meter: CaptureMeter) {
        val pcm = ByteArray(1280) // 40 ms, even on a slow recognition provider
        var lastRead = 0L
        var lastUpdate = -50_000L
        var checkSilence = 0L
        var peak = 0f
        var startMic = true
        while (!closing) {
            if (paused) {
                if (mic.recordingState == AudioRecord.RECORDSTATE_RECORDING) mic.stop()
                startMic = true
                SystemClock.sleep(25)
                continue
            }
            if (startMic) {
                mic.startRecording()
                startMic = false
                lastRead = SystemClock.elapsedRealtime()
            }
            check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            // A stalled input must never strand Stop on a blocking microphone read.
            val count = mic.read(pcm, 0, pcm.size, AudioRecord.READ_NON_BLOCKING)
            check(count >= 0)
            if (count == 0) {
                check(SystemClock.elapsedRealtime() - lastRead < 3_000)
                SystemClock.sleep(15)
                continue
            }
            lastRead = SystemClock.elapsedRealtime()
            if (paused || closing) continue
            if (Build.VERSION.SDK_INT >= 29 && meter.micros >= checkSilence) {
                checkSilence = meter.micros + 500_000
                // Calls or higher-priority captures may mute this client. Do not label muted input as recording.
                check(mic.activeRecordingConfiguration?.isClientSilenced != true)
            }
            writer.append(pcm, count, meter.micros)
            meter.add(pcm, count)
            feed(pcm, count)
            val time = meter.micros
            peak = maxOf(peak, meter.level)
            if (time - lastUpdate >= 50_000) {
                val level = peak
                peak = 0f
                val warning = if (meter.quiet) meter.issue ?: CaptureIssue.WEAK else null
                main.post { progress(level, time / 1_000, warning) }
                lastUpdate = time
            }
        }
    }
}

/** Worker-confined AAC-LC encoder. Input and output waits are bounded independently. */
private class AacWriter : java.io.Closeable {
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
    private val info = MediaCodec.BufferInfo()
    private var muxer: MediaMuxer? = null
    private var journal: CaptureJournal? = null
    private var track = -1
    private var wroteSamples = false
    private var primingOffset = 0L

    fun start(file: File, copy: File) {
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, CAPTURE_RATE, 1)
        format.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        format.setInteger(MediaFormat.KEY_BIT_RATE, 48_000)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
        muxer = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        journal = CaptureJournal(copy)
    }

    private fun input(): Int {
        val deadline = SystemClock.elapsedRealtime() + 2_000
        while (true) {
            val slot = codec.dequeueInputBuffer(10_000)
            if (slot >= 0) return slot
            drain(false)
            check(SystemClock.elapsedRealtime() < deadline)
        }
    }

    fun append(pcm: ByteArray, size: Int, time: Long) {
        var offset = 0
        while (offset < size) {
            val slot = input()
            val buffer = checkNotNull(codec.getInputBuffer(slot))
            buffer.clear()
            val bytes = minOf(buffer.remaining(), size - offset) and -2
            check(bytes > 0)
            buffer.put(pcm, offset, bytes)
            val pts = time + offset / 2 * 1_000_000L / CAPTURE_RATE
            codec.queueInputBuffer(slot, 0, bytes, pts, 0)
            offset += bytes
            drain(false)
        }
    }

    private fun drain(ending: Boolean) {
        val target = checkNotNull(muxer)
        val deadline = SystemClock.elapsedRealtime() + 3_000
        while (true) {
            check(SystemClock.elapsedRealtime() < deadline)
            val index = codec.dequeueOutputBuffer(info, if (ending) 10_000L else 0L)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> if (!ending) return
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    track = target.addTrack(codec.outputFormat)
                    target.start()
                }
                index >= 0 -> {
                    try {
                        if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                            // Some AAC codecs report a negative priming timestamp. MP4 requires nonnegative PTS.
                            if (!wroteSamples && info.presentationTimeUs < 0) primingOffset = -info.presentationTimeUs
                            info.presentationTimeUs += primingOffset
                            val frame = checkNotNull(codec.getOutputBuffer(index))
                            target.writeSampleData(track, frame, info)
                            frame.limit(info.offset + info.size).position(info.offset)
                            journal?.write(frame, info.size)
                            wroteSamples = true
                        }
                    } finally { codec.releaseOutputBuffer(index, false) }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }

    fun finish(time: Long) {
        check(time > 0)
        codec.queueInputBuffer(input(), 0, 0, time, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        drain(true)
        check(wroteSamples)
        checkNotNull(muxer).stop()
    }

    override fun close() {
        runCatching { codec.release() }
        runCatching { muxer?.release() }
        journal?.close()
    }
}
