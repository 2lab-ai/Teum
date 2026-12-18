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
    let onRetranscribe: ((String) -> Void)?
    @StateObject private var audioRecordingService = AudioRecordingService.shared

    var body: some View {
        if audioFilePath != nil || audioRecordingService.state == .recording {
            VStack(spacing: 12) {
                if let audioPath = audioFilePath {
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

                        if let text = transcribedText, !text.isEmpty {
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
                }

                if audioRecordingService.state == .recording {
                    RecordingIndicatorView(duration: audioRecordingService.recordingTime)
                        .padding(.horizontal)
                }
            }
            .padding(.vertical, 8)
        }
    }
}
