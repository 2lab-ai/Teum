import TeumCore
import TeumApple
import SwiftUI

struct AudioPlayerView: View {
    let recording: AudioRecording
    let detectedLanguage: String?
    let isTranscribing: Bool
    let onLanguageChange: ((String) -> Void)?

    @StateObject private var audioService = AudioRecordingService.shared
    @State private var preparingPlayback: Task<Void, Never>?
    @State private var showingPlaybackError = false

    // The editor creates temporary recording models on each render. The
    // persisted file name stays stable as playback progress updates the view.
    private var isCurrent: Bool { audioService.currentRecording?.fileName == recording.fileName }
    private var isPlaying: Bool { isCurrent && audioService.state == .playing }
    private var currentTime: TimeInterval { isCurrent ? audioService.playbackTime : 0 }

    var body: some View {
        VStack(spacing: 8) {
            // Minimalist player UI (Threads-style)
            HStack(spacing: 12) {
                // Language indicator / Transcription status
                if isTranscribing {
                    // Show spinner while transcribing
                    HStack(spacing: 4) {
                        ProgressView()
                            .scaleEffect(0.7)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.1))
                    .cornerRadius(6)
                } else if onLanguageChange != nil {
                    let language = detectedLanguage ?? "Auto"
                    // Show language menu button
                    Menu {
                        languageMenuContent()
                    } label: {
                        HStack(spacing: 4) {
                            Text(languageText(language: language))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundColor(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08))
                        .cornerRadius(6)
                    }
                } else {
                    // Empty space when no language or transcription
                    Color.clear
                        .frame(width: 0, height: 24)
                }

                // Play/Pause button
                Button(action: togglePlayback) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Color("backgroundPrimary"))
                        .frame(width: 36, height: 36)
                        .background(Color.primary)
                        .clipShape(Circle())
                }
                .disabled(audioService.isRecording || preparingPlayback != nil)
                .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))

                // Progress bar
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Background track
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.2))
                            .frame(height: 4)

                        // Progress fill
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary)
                            .frame(width: progressWidth(for: geometry.size.width), height: 4)
                    }
                }
                .frame(height: 4)

                // Duration label
                Text(formatTime(currentTime) + " / " + recording.formattedDuration)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05))
            .cornerRadius(8)
        }
        .onDisappear {
            preparingPlayback?.cancel()
            if isCurrent { audioService.stopPlayback() }
        }
        .alert("Playback failed", isPresented: $showingPlaybackError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func togglePlayback() {
        if isPlaying {
            audioService.pausePlayback()
            return
        }
        guard preparingPlayback == nil else { return }
        preparingPlayback = Task {
            defer { preparingPlayback = nil }
            guard !Task.isCancelled else { return }
            let fileURL = audioService.recordingsDirectory.appendingPathComponent(recording.fileName)
            let metadata = AudioRecordingMetadata(
                id: recording.id,
                fileName: recording.fileName,
                duration: recording.duration,
                fileSize: recording.fileSize,
                createdAt: recording.createdAt,
                fileURL: fileURL,
                transcription: recording.transcription,
                noteId: recording.noteId
            )
            do {
                try await audioService.startPlayback(metadata: metadata)
            } catch is CancellationError {
                // A new recording or a different note took over the audio session.
            } catch {
                if !Task.isCancelled { showingPlaybackError = true }
            }
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func progressWidth(for totalWidth: CGFloat) -> CGFloat {
        guard recording.duration > 0 else { return 0 }
        let progress = currentTime / recording.duration
        return totalWidth * CGFloat(min(1, max(0, progress)))
    }

    private static let languages: [(code: String, english: String, label: String)] = [
        ("ko", "korean", "한국어"), ("en", "english", "English"),
        ("ja", "japanese", "日本語"), ("zh", "chinese", "中文"),
        ("es", "spanish", "Español"), ("fr", "french", "Français"),
        ("de", "german", "Deutsch"), ("ru", "russian", "Русский"),
    ]

    private func languageText(language: String) -> String {
        let value = language.lowercased()
        return Self.languages.first { $0.code == value || $0.english == value }?.code.uppercased() ?? NSLocalizedString("audio_language_auto", comment: "")
    }

    @ViewBuilder
    private func languageMenuContent() -> some View {
        ForEach(Self.languages.indices, id: \.self) { index in
            let item = Self.languages[index]
            Button {
                onLanguageChange?(item.code)
            } label: {
                if languageText(language: detectedLanguage ?? "") == item.code.uppercased() {
                    Label(item.label, systemImage: "checkmark")
                } else {
                    Text(item.label)
                }
            }
        }
    }
}
