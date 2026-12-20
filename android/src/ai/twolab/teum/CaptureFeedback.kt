package ai.twolab.teum

import android.content.Context
import android.media.MediaMetadataRetriever
import android.speech.SpeechRecognizer
import java.io.File

internal fun encodedDuration(file: File): Long? = runCatching {
    val source = MediaMetadataRetriever()
    try {
        source.setDataSource(file.path)
        source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
    } finally { source.release() }
}.getOrNull()

// Store only an enum scoped to this device's attachment. No transcript, token or backup format change.
private val Context.captureIssues get() = getSharedPreferences("teum-capture-issues", Context.MODE_PRIVATE)

internal fun Context.captureIssue(audio: Attachment) =
    rememberedIssue(captureIssues.getString(audio.fileName, null))

internal fun Context.markCapture(audio: Attachment, issue: CaptureIssue?) {
    captureIssues.edit().putString(audio.fileName, issue?.name).apply()
}

internal fun speechIssue(code: Int) = when (code) {
    SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE, SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> CaptureIssue.MODEL
    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> CaptureIssue.PERMISSION
    SpeechRecognizer.ERROR_SPEECH_TIMEOUT, SpeechRecognizer.ERROR_NO_MATCH -> CaptureIssue.NO_WORDS
    else -> CaptureIssue.FAILED
}

internal fun Context.issueText(issue: CaptureIssue) = when (issue) {
    CaptureIssue.SILENT -> local("마이크 입력 없음", "No microphone input")
    CaptureIssue.WEAK -> local("마이크 입력이 약해요", "Low microphone input")
    CaptureIssue.UNAVAILABLE -> local("기기 내 전사 미지원", "On-device speech unavailable")
    CaptureIssue.MODEL -> local("음성 인식 언어 모델 필요", "Speech language model needed")
    CaptureIssue.PERMISSION -> local("마이크 권한 필요", "Microphone access needed")
    CaptureIssue.INTERRUPTED -> local("전사가 중단됐어요", "Transcription interrupted")
    CaptureIssue.NO_WORDS -> local("인식한 말이 없어요", "No speech recognized")
    CaptureIssue.FAILED -> local("전사를 마치지 못했어요", "Transcription failed")
}
