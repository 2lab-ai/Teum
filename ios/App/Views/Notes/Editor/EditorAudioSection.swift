import TeumCore
import TeumApple
import SwiftUI

/// Audio controls section for DayNoteEditor
struct EditorAudioSection: View {
    let note: DayNote?
    let audioFilePath: String?
    let audioDuration: TimeInterval?
    let transcribedText: String?
    let detectedLanguage: String?
    let isTranscribing: Bool
    let canRetry: Bool
    let onRetranscribe: ((String) -> Void)?
    @StateObject private var audioRecordingService = AudioRecordingService.shared

    var body: some View {
        if audioRecordingService.isRecording {
            QuickNoteRecordingIndicator(recordingPhase: .recording, recordingTime: audioRecordingService.recordingTime,
                                        onStop: nil)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color("backgroundSecondary"), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal)
        } else if let audioPath = audioFilePath {
            VStack(spacing: 8) {
                // Create a temporary AudioRecording for playback
                let recording = AudioRecording(
                    noteId: note?.id ?? UUID(),
                    fileName: URL(fileURLWithPath: audioPath).lastPathComponent,
                    duration: audioDuration ?? 0,
                    fileSize: 0,
                    transcription: transcribedText
                )
                AudioPlayerView(
                    recording: recording,
                    detectedLanguage: detectedLanguage,
                    isTranscribing: isTranscribing,
                    onLanguageChange: onRetranscribe
                )
                .padding(.horizontal)

                if let onRetranscribe, !isTranscribing, canRetry, note?.transcriptionStatus != .completed {
                    Button {
                        onRetranscribe(LanguageService.shared.currentLanguage)
                    } label: {
                        Label("voice.retry", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("voice.retry")
                }
                if let text = transcribedText, !text.isEmpty {
                    if canRetry, note?.transcriptionStatus != .completed {
                        Text("voice.draft")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    ScrollView {
                        Text(text)
                            .font(.subheadline)
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 108)
                    .background(Color("backgroundSecondary"), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }
            }
            .padding(.vertical, 8)
        }
    }
}
