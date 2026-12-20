package ai.twolab.teum

import kotlin.math.log10
import kotlin.math.roundToLong
import java.util.Locale

internal const val CAPTURE_RATE = 16_000

// Local-only details. Keep the cross-platform pending/failed/completed values unchanged.
internal enum class CaptureIssue { SILENT, WEAK, UNAVAILABLE, MODEL, PERMISSION, INTERRUPTED, NO_WORDS, FAILED }

internal fun rememberedIssue(code: String?) = CaptureIssue.entries.firstOrNull { it.name == code }

internal fun failedRecognition(input: CaptureIssue?, engine: CaptureIssue?) = when (input) {
    CaptureIssue.SILENT, CaptureIssue.WEAK, CaptureIssue.INTERRUPTED -> input
    else -> engine ?: input ?: CaptureIssue.FAILED
}

internal fun voiceDuration(seconds: Double, mediaMillis: Long?): Long =
    mediaMillis?.takeIf { it > 0 } ?: if (seconds.isFinite() && seconds > 0) (seconds * 1000).roundToLong() else 0

internal fun voiceTime(millis: Long): String {
    val seconds = millis.coerceAtLeast(0) / 1000
    val clock = String.format(Locale.ROOT, "%02d:%02d", seconds / 60 % 60, seconds % 60)
    return if (seconds < 3600) clock else "${seconds / 3600}:$clock"
}

/** Mono PCM16 from AudioRecord. The same samples are metered and timestamped for AAC. */
internal class CaptureMeter {
    private var samples = 0L
    private var lastSignal = 0L
    val micros get() = samples * 1_000_000L / CAPTURE_RATE
    val quiet get() = samples - lastSignal >= 2 * CAPTURE_RATE
    val issue get() = when {
        silent -> CaptureIssue.SILENT
        lastSignal == 0L -> CaptureIssue.WEAK
        else -> null
    }
    var silent = true
        private set
    var level = 0f
        private set

    fun add(pcm: ByteArray, size: Int) {
        require(size in 2..pcm.size && size % 2 == 0)
        var energy = 0L
        for (i in 0 until size step 2) {
            val value = (pcm[i].toInt() and 255) or (pcm[i + 1].toInt() shl 8)
            energy += value * value
        }
        val frames = size / 2
        samples += frames
        // Keep very soft voices eligible for recognition. Only skip digital silence.
        if (energy != 0L) silent = false
        val db = 10 * log10(energy.coerceAtLeast(1L) / (frames * 32768.0 * 32768.0))
        if (db > -60) lastSignal = samples
        val linear = ((db + 60) / 60).coerceIn(0.0, 1.0)
        level = (linear * linear).toFloat()
    }
}

/** Hypotheses replace one another. A segmented recognizer commits only completed utterances. */
internal class CapturePreview {
    private val words = StringBuilder()
    private var hypothesis = ""
    val text get() = when {
        words.isEmpty() -> hypothesis
        hypothesis.isEmpty() -> words.toString()
        else -> "$words $hypothesis"
    }

    fun partial(value: String) {
        if (value.isNotBlank()) hypothesis = value.trim()
    }

    fun segment(value: String) {
        val utterance = value.trim().ifEmpty { hypothesis }
        if (utterance.isNotEmpty()) {
            if (words.isNotEmpty()) words.append(' ')
            words.append(utterance)
        }
        hypothesis = ""
    }
}

// Only the original, still-attached take can accept the result of the background file pass.
// Keep the provisional words in the encrypted attachment if the final pass fails.
internal fun Note.withRecognition(take: Attachment, result: String?): Note? {
    if (deletedAt != null || transcriptionStatus != "pending" || take !in attachments) return null
    val final = result?.trim()?.takeIf { it.isNotEmpty() } ?: return copy(transcriptionStatus = "failed")
    return copy(
        text = text.ifBlank { final },
        attachments = attachments.map { if (it == take) take.copy(transcription = final) else it },
        transcriptionStatus = "completed"
    )
}

/** Keep at most three seconds while a speech model starts. Saturation disables only the preview. */
internal class SpeechBacklog(capacity: Int = CAPTURE_RATE * 2 * 3) {
    private val pending = ByteArray(capacity)
    private var count = 0

    fun offer(bytes: ByteArray, size: Int, write: (ByteArray, Int) -> Int): Boolean {
        if (size > pending.size - count) return false
        bytes.copyInto(pending, count, 0, size)
        count += size
        val written = write(pending, count)
        if (written !in 0..count) return false
        count -= written
        if (count > 0 && written > 0) pending.copyInto(pending, 0, written, written + count)
        return true
    }

    fun clear() {
        pending.fill(0)
        count = 0
    }
}
