package ai.twolab.teum

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants

/** Speech is a consumer of the recorder's samples. Never block the encoder on a slow model. */
private class SpeechPipe : java.io.Closeable {
    private val descriptors = ParcelFileDescriptor.createPipe()
    val source get() = descriptors[0]
    private val sink get() = descriptors[1].fileDescriptor
    private val backlog = SpeechBacklog()
    private var closed = false

    fun configure() {
        Os.fcntlInt(sink, OsConstants.F_SETFL, Os.fcntlInt(sink, OsConstants.F_GETFL, 0) or OsConstants.O_NONBLOCK)
    }

    @Synchronized fun offer(bytes: ByteArray, size: Int): Boolean {
        if (closed) return true
        return backlog.offer(bytes, size, ::write)
    }

    private fun write(bytes: ByteArray, size: Int) = try {
        Os.write(sink, bytes, 0, size)
    } catch (e: ErrnoException) {
        if (e.errno == OsConstants.EAGAIN || e.errno == OsConstants.EINTR) 0 else -1
    } catch (_: java.io.IOException) {
        -1
    }

    @Synchronized override fun close() {
        if (closed) return
        closed = true
        descriptors.forEach { runCatching { it.close() } }
        backlog.clear()
    }
}

/** Owned by a single take. All methods except offer run on the main thread. */
internal class CaptureSpeech(private val context: Context, private val refresh: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val preview = CapturePreview()
    private var recognizer: SpeechRecognizer? = null
    @Volatile private var pipe: SpeechPipe? = null
    private val restart = Runnable { start() }
    private var busyRetries = 0
    var issue: CaptureIssue? = if (OfflineSpeech.available(context)) null else CaptureIssue.UNAVAILABLE
        private set
    private val unavailable get() = issue != null
    val text get() = preview.text

    fun offer(bytes: ByteArray, size: Int) {
        val current = pipe ?: return
        if (!runCatching { current.offer(bytes, size) }.getOrDefault(false)) {
            current.close()
            main.post { if (pipe === current) fail() }
        }
    }

    // Queue the very first frame while the main thread creates the local recognizer.
    fun prepare() {
        if (unavailable || pipe != null) return
        try {
            val channel = SpeechPipe()
            try { channel.configure() } catch (e: Exception) { channel.close(); throw e }
            pipe = channel
        } catch (_: Exception) { fail() }
    }

    fun start() {
        prepare()
        if (recognizer != null) return
        val channel = pipe ?: return
        try {
            val speech = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            recognizer = speech
            speech.setRecognitionListener(object : RecognitionListener {
                private fun words(bundle: Bundle?) =
                    bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()

                override fun onPartialResults(results: Bundle?) {
                    if (pipe !== channel) return
                    preview.partial(words(results))
                    refresh()
                }

                override fun onSegmentResults(results: Bundle) {
                    if (pipe !== channel) return
                    preview.segment(words(results))
                    refresh()
                }

                override fun onEndOfSegmentedSession() = next("")
                override fun onResults(results: Bundle?) = next(words(results))

                private fun next(result: String, delay: Long = 250) {
                    if (pipe !== channel) return
                    preview.segment(result)
                    stop()
                    refresh()
                    // Some providers end after an utterance even with segmented mode requested.
                    prepare()
                    if (!unavailable) main.postDelayed(restart, delay)
                }

                override fun onError(error: Int) {
                    if (pipe !== channel) return
                    when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> next("")
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> {
                            if (++busyRetries <= 3) next("", 500L * busyRetries) else fail()
                        }
                        else -> fail(speechIssue(error))
                    }
                }
                override fun onBeginningOfSpeech() {}
                override fun onReadyForSpeech(params: Bundle?) { if (pipe === channel) busyRetries = 0 }
                override fun onRmsChanged(value: Float) {} // Meter the recorded PCM even without Speech.
                override fun onBufferReceived(data: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onEvent(type: Int, params: Bundle?) {}
            })
            speech.startListening(speechRequest(context, channel.source, 1, CAPTURE_RATE)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true))
        } catch (_: Exception) { fail() }
    }

    private fun fail(reason: CaptureIssue = CaptureIssue.FAILED) {
        issue = reason
        stop()
        refresh()
    }

    fun stop() {
        main.removeCallbacks(restart)
        val old = pipe
        pipe = null
        old?.close()
        runCatching { recognizer?.destroy() }
        recognizer = null
        preview.segment("")
    }
}
