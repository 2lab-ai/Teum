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
    @State private var showingRetranscribeMenu = false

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

                        // Transcription with language display
                        if let text = transcribedText {
                            VStack(alignment: .leading, spacing: 4) {
                                // Transcription text with long press
                                Text(text)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .padding(.horizontal)
                                    .padding(.vertical, 8)
                                    .background(Color.gray.opacity(0.05))
                                    .cornerRadius(8)
                                    .padding(.horizontal)
                                    .contextMenu {
                                        if onRetranscribe != nil {
                                            Button(action: { onRetranscribe?("ko") }) {
                                                Label("다시 전사하기 (한국어)", systemImage: "arrow.clockwise")
                                            }
                                            Button(action: { onRetranscribe?("en") }) {
                                                Label("Retranscribe (English)", systemImage: "arrow.clockwise")
                                            }
                                            Button(action: { onRetranscribe?("ja") }) {
                                                Label("再転写 (日本語)", systemImage: "arrow.clockwise")
                                            }
                                            Button(action: { onRetranscribe?("zh") }) {
                                                Label("重新转录 (中文)", systemImage: "arrow.clockwise")
                                            }
                                        }
                                    }
                            }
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

    private func languageDisplay(for language: String) -> String {
        switch language.lowercased() {
        case "ko", "korean":
            "🇰🇷 한국어"
        case "en", "english":
            "🇺🇸 English"
        case "ja", "japanese":
            "🇯🇵 日本語"
        case "zh", "chinese":
            "🇨🇳 中文"
        case "es", "spanish":
            "🇪🇸 Español"
        case "fr", "french":
            "🇫🇷 Français"
        case "de", "german":
            "🇩🇪 Deutsch"
        case "ru", "russian":
            "🇷🇺 Русский"
        default:
            language.capitalized
        }
    }
}
