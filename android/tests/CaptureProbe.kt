package ai.twolab.teum

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sin

// Runs on the host JVM. The PCM, partial callbacks and edits are synthetic.
// Persisted AAC playback and the Android speech provider require a device.
private fun block(peak: Int): ByteArray {
    val pcm = ByteBuffer.allocate(1280).order(ByteOrder.LITTLE_ENDIAN)
    repeat(640) { pcm.putShort((peak * sin(it * Math.PI / 8)).toInt().toShort()) }
    return pcm.array()
}

private fun meter() {
    val samples = CaptureMeter()
    val silence = block(0)
    repeat(50) { samples.add(silence, silence.size) }
    check(samples.micros == 2_000_000L && samples.quiet && samples.silent)
    check(samples.level == 0f && samples.issue == CaptureIssue.SILENT)
    val soft = CaptureMeter()
    soft.add(block(10), silence.size)
    check(soft.issue == CaptureIssue.WEAK && !soft.silent)
    val speech = block(12_000)
    samples.add(speech, 640)
    val low = samples.level
    check(low > 0 && !samples.quiet && !samples.silent)
    check(samples.micros == 2_020_000L)
    samples.add(block(27_000), silence.size)
    check(samples.level > low && samples.level <= 1f)
    repeat(50) { samples.add(silence, silence.size) }
    check(samples.level == 0f && samples.quiet && !samples.silent && samples.issue == null)
    // Pause adds no input. AAC timestamps only advance with PCM frames.
    val beforeResume = samples.micros
    samples.add(speech, speech.size)
    check(samples.micros == beforeResume + 40_000L && !samples.quiet)
    check(runCatching { samples.add(speech, 3) }.isFailure)
}

private fun stalledRecognition() {
    val waiting = SpeechBacklog(8)
    val bytes = byteArrayOf(1, 2, 3, 4)
    check(waiting.offer(bytes, 4) { _, _ -> 0 })
    bytes.fill(5) // The microphone reuses this array.
    check(waiting.offer(bytes, 2) { data, count ->
        check(data.copyOf(count).contentEquals(byteArrayOf(1, 2, 3, 4, 5, 5)))
        3 // The OS pipe accepted only part of the buffered audio.
    })
    check(waiting.offer(bytes, 2) { data, count ->
        check(data.copyOf(count).contentEquals(byteArrayOf(4, 5, 5, 5, 5)))
        count
    })
    repeat(2) { check(waiting.offer(bytes, 4) { _, _ -> 0 }) }
    check(!waiting.offer(bytes, 4) { _, _ -> error("An overloaded consumer cannot stall the call") })
    waiting.clear()
    check(waiting.offer(bytes, 2) { data, count ->
        check(count == 2 && data.drop(2).all { it.toInt() == 0 })
        count
    })
}

private fun captions() {
    val text = CapturePreview()
    text.partial("오늘")
    text.partial("오늘은 흐려요")
    check(text.text == "오늘은 흐려요")
    text.segment("오늘은 맑아요")
    text.partial("다음")
    check(text.text == "오늘은 맑아요 다음")
    text.segment("다음 문장")
    check(text.text == "오늘은 맑아요 다음 문장")
    text.partial("휴식")
    text.segment("")
    check(text.text.endsWith("다음 문장 휴식"))
    check(CapturePreview().text.isEmpty())
}

private fun savedNote() {
    val take = Attachment(kind = "audio", fileName = "take.m4a", transcription = "임시")
    val note = Note(attachments = listOf(take), transcriptionStatus = "pending")
    val complete = checkNotNull(note.withRecognition(take, " 최종 "))
    check(complete.id == note.id && complete.text == "최종")
    check(complete.attachments.single().transcription == "최종" && complete.transcriptionStatus == "completed")
    val failed = checkNotNull(note.withRecognition(take, " "))
    check(failed.text.isEmpty() && failed.attachments.single().transcription == "임시" && failed.transcriptionStatus == "failed")
    check(note.copy(text = "직접 쓴 글").withRecognition(take, "최종")?.text == "직접 쓴 글")
    check(note.copy(deletedAt = 123).withRecognition(take, "최종") == null)
    check(note.copy(attachments = emptyList()).withRecognition(take, "최종") == null)
    check(note.copy(attachments = listOf(take.copy(fileName = "changed.m4a"))).withRecognition(take, "최종") == null)
    check(complete.withRecognition(take, "늦은 결과") == null)
}

private fun journal() {
    // ffprobe reads the same bytes as aac, 16000 Hz, mono.
    val frames = listOf(1, 7, 400, 8184).map { size -> ByteArray(size) { (it * 31 + size).toByte() } }
    val whole = frames.fold(ByteArray(0)) { all, frame -> all + Adts.header(frame.size, CAPTURE_RATE) + frame }
    fun read(data: ByteArray) = Adts.frames(data).map { data.copyOfRange(it.first, it.last + 1) }
    check(read(whole).zip(frames).all { (a, b) -> a.contentEquals(b) } && read(whole).size == frames.size)
    // Killed in the middle of a frame, in the middle of a header and before the first frame.
    check(read(whole.copyOf(whole.size - 1)).size == 3)
    check(read(whole.copyOf(7 + 1 + 5)).size == 1)
    check(read(ByteArray(0)).isEmpty() && read(whole.copyOf(6)).isEmpty() && read(ByteArray(64)).isEmpty())
    check(runCatching { Adts.header(8185, CAPTURE_RATE) }.isFailure && runCatching { Adts.header(10, 16_001) }.isFailure)
    check(Adts.config(16_000).contentEquals(byteArrayOf(0x14, 0x08)))
}

fun main() {
    journal()
    check(voiceTime(0) == "00:00" && voiceTime(65_999) == "01:05" && voiceTime(7_267_000) == "2:01:07")
    check(voiceTime(voiceDuration(17.95, 18_014L)) == "00:18")
    check(voiceTime(voiceDuration(17.95, null)) == "00:17")
    check(voiceTime(voiceDuration(17.95, 0)) == "00:17")
    for (issue in CaptureIssue.entries) check(rememberedIssue(issue.name) == issue)
    check(rememberedIssue(null) == null && rememberedIssue("legacy") == null)
    check(failedRecognition(CaptureIssue.SILENT, CaptureIssue.UNAVAILABLE) == CaptureIssue.SILENT)
    check(failedRecognition(CaptureIssue.WEAK, CaptureIssue.NO_WORDS) == CaptureIssue.WEAK)
    check(failedRecognition(null, CaptureIssue.MODEL) == CaptureIssue.MODEL)
    check(failedRecognition(null, null) == CaptureIssue.FAILED)
    meter()
    stalledRecognition()
    captions()
    savedNote()
    println("CaptureProbe OK · PCM levels, durable reasons, media duration, sample clock, pipe backpressure, partial captions, edits and stale results")
}
