package ai.twolab.teum

import android.content.Context
import android.content.Intent
import android.media.*
import android.os.*
import android.speech.*
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

/** The device recognizer is the only transcription provider. A missing model
 * leaves the original recording intact. Process one short PCM segment at a
 * time so memory usage does not depend on the duration of the recording. */
internal object OfflineSpeech {
    private val lane = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    fun available(c: Context) = Build.VERSION.SDK_INT >= 33 &&
        runCatching { SpeechRecognizer.isOnDeviceRecognitionAvailable(c) }.getOrDefault(false)

    fun transcribe(context: Context, audio: Attachment, done: (String?) -> Unit) {
        val c = context.applicationContext
        lane.execute {
            val previous = c.captureIssue(audio)
            var problem: CaptureIssue? = null
            val text = runCatching {
                if (!available(c)) {
                    problem = CaptureIssue.UNAVAILABLE
                    return@runCatching null
                }
                decode(c, Media.file(c, audio), failure = { problem = it }).takeIf { it.isNotBlank() }
            }.getOrNull()
            main.post {
                if (Media.file(c, audio).isFile) {
                    c.markCapture(audio, if (text == null) failedRecognition(previous, problem) else null)
                }
                done(text)
            }
        }
    }

    // Older attachments have no local reason code. Inspect only short failed clips off the UI thread.
    fun inspectInput(c: Context, source: File): CaptureIssue? = runCatching {
        val meter = CaptureMeter()
        decode(c, source, meter)
        if (meter.micros > 0) meter.issue else null
    }.getOrNull()

    private fun decode(c: Context, source: File, inspect: CaptureMeter? = null,
        failure: (CaptureIssue) -> Unit = {}): String {
        val input = MediaExtractor()
        var decoder: MediaCodec? = null
        val part = File.createTempFile("speech-", ".pcm", c.cacheDir)
        val words = mutableListOf<String>()
        try {
            input.setDataSource(source.path)
            val track = (0 until input.trackCount).first { input.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
            input.selectTrack(track)
            val format = input.getTrackFormat(track)
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            decoder = codec
            codec.configure(format, null, null, 0)
            codec.start()
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val info = MediaCodec.BufferInfo()
            var eof = false
            part.outputStream().channel.use { pcm ->
                fun process() {
                    if (pcm.size() == 0L) return
                    val latch = CountDownLatch(1)
                    var result: String? = null
                    main.post {
                        listen(c, part, channels, rate, failure) { result = it; latch.countDown() }
                    }
                    check(latch.await(95, java.util.concurrent.TimeUnit.SECONDS))
                    val text = checkNotNull(result)
                    if (text.isNotBlank()) words.add(text)
                    pcm.truncate(0)
                    pcm.position(0)
                }
                val deadline = SystemClock.elapsedRealtime() + 5_000
                while (true) {
                    if (inspect != null) check(SystemClock.elapsedRealtime() < deadline)
                    if (!eof) {
                        val i = codec.dequeueInputBuffer(10000)
                        if (i >= 0) {
                            val buffer = codec.getInputBuffer(i)!!
                            val count = input.readSampleData(buffer, 0)
                            eof = count < 0
                            if (eof) codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            else {
                                codec.queueInputBuffer(i, 0, count, input.sampleTime, 0)
                                input.advance()
                            }
                        }
                    }
                    val index = codec.dequeueOutputBuffer(info, 10000)
                    if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val output = codec.outputFormat
                        channels = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        rate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        if (output.containsKey(MediaFormat.KEY_PCM_ENCODING))
                            require(output.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_16BIT)
                    } else if (index >= 0) {
                        if (info.size > 0) {
                            val data = codec.getOutputBuffer(index)!!
                            if (inspect == null) {
                                while (data.hasRemaining()) pcm.write(data)
                            } else {
                                val bytes = ByteArray(data.remaining())
                                data.get(bytes)
                                inspect.add(bytes, bytes.size)
                            }
                        }
                        codec.releaseOutputBuffer(index, false)
                        if (inspect != null && inspect.issue == null) break
                        if (pcm.size() >= channels * rate * 2L * 20) process()
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
                process()
            }
            return words.joinToString(" ")
        } finally {
            input.release()
            decoder?.release()
            part.delete()
        }
    }

    fun listen(c: Context, file: File? = null, channels: Int = 1, rate: Int = 16000,
               failure: (CaptureIssue) -> Unit = {}, done: (String?) -> Unit): () -> Unit {
        var recognizer: SpeechRecognizer? = null
        var source: ParcelFileDescriptor? = null
        var closed = false
        lateinit var timeout: Runnable
        fun finish(text: String?, cancelled: Boolean = false) {
            if (closed) return
            closed = true
            main.removeCallbacks(timeout)
            runCatching { recognizer?.destroy() }
            runCatching { source?.close() }
            if (!cancelled) done(text)
        }
        timeout = Runnable { finish(null) }
        runCatching {
            check(Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(c))
            val speech = SpeechRecognizer.createOnDeviceSpeechRecognizer(c)
            recognizer = speech
            speech.setRecognitionListener(object : RecognitionListener {
                private val segments = mutableListOf<String>()
                private fun words(result: Bundle?) =
                    result?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()

                override fun onSegmentResults(results: Bundle) {
                    words(results)?.takeIf { it.isNotBlank() }?.let { segments.add(it) }
                }
                override fun onEndOfSegmentedSession() = finish(segments.joinToString(" "))
                override fun onResults(results: Bundle?) {
                    finish(words(results)?.takeIf { it.isNotEmpty() } ?: segments.joinToString(" "))
                }
                override fun onError(error: Int) {
                    if (!closed) failure(speechIssue(error))
                    val empty = error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
                    finish(if (empty) segments.joinToString(" ") else null)
                }
                override fun onBeginningOfSpeech() {}
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onRmsChanged(value: Float) {}
                override fun onBufferReceived(data: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(results: Bundle?) {}
                override fun onEvent(type: Int, params: Bundle?) {}
            })
            if (file != null) {
                check(Build.VERSION.SDK_INT >= 33)
                source = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            }
            val request = speechRequest(c, source, channels, rate)
            main.postDelayed(timeout, 90000)
            speech.startListening(request)
        }.onFailure { finish(null) }
        return { finish(null, cancelled = true) }
    }
}

/** Only explicit text dictation can use the recognizer's own microphone. */
internal fun speechRequest(c: Context, source: ParcelFileDescriptor?, channels: Int, rate: Int): Intent {
    val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, c.local("ko-KR", "en-US"))
        .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
    if (source != null) {
        check(Build.VERSION.SDK_INT >= 33)
        request.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, source)
            .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, channels)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, rate)
            .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
    }
    return request
}
