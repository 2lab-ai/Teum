import AVFoundation
import TeumCore
import TeumApple
import SwiftUI
import UniformTypeIdentifiers

struct AudioPlayerView: View {
    let recording: AudioRecording
    let detectedLanguage: String?
    let isTranscribing: Bool
    let onLanguageChange: ((String) -> Void)?

    @StateObject private var audioService = AudioRecordingService.shared
    @State private var isPlaying = false
    @State private var currentTime: TimeInterval = 0
    @State private var progressTimer: Timer?
    @State private var hasAppeared = false
    @State private var showingLanguageMenu = false
    @State private var showCopiedToast = false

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
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(6)
                } else if let language = detectedLanguage, onLanguageChange != nil {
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
                        .background(Color.accentColor.opacity(0.8))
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
                        .foregroundColor(.primary)
                        .frame(width: 32, height: 32)
                        .background(Color.gray.opacity(0.1))
                        .clipShape(Circle())
                }

                // Progress bar
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Background track
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.gray.opacity(0.2))
                            .frame(height: 4)

                        // Progress fill
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.accentColor)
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
            .background(Color.gray.opacity(0.05))
            .cornerRadius(8)

            // Transcription removed - it was causing duplication
            // The transcription is already shown in the note text
        }
        .onAppear {
            hasAppeared = true
            // Sync with current audio service state
            updatePlaybackState()
        }
        .onDisappear {
            hasAppeared = false
            if isPlaying {
                stopPlayback()
            }
        }
        .onChange(of: audioService.state) { _, _ in
            if hasAppeared {
                updatePlaybackState()
            }
        }
        .overlay(alignment: .top) {
            if showCopiedToast {
                Text("Audio copied to clipboard")
                    .font(.system(size: 14))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 10)
            }
        }
    }

    private func copyAudioToClipboard() {
        // Get the audio file URL
        let fileURL = audioService.recordingsDirectory.appendingPathComponent(recording.fileName)

        // Check if file exists
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            MonoLogger.app.warning("Audio file not found at: \(fileURL.path)")
            return
        }

        // Copy to pasteboard
        if let audioData = try? Data(contentsOf: fileURL) {
            let pasteboard = UIPasteboard.general

            // Set audio data with appropriate UTI
            pasteboard.setData(audioData, forPasteboardType: UTType.audio.identifier)

            // Also set the file URL for apps that prefer file URLs
            pasteboard.url = fileURL

            // Show toast
            withAnimation(.easeInOut(duration: 0.3)) {
                showCopiedToast = true
            }

            // Hide toast after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                withAnimation(.easeInOut(duration: 0.3)) {
                    showCopiedToast = false
                }
            }
        }
    }

    private func togglePlayback() {
        if isPlaying {
            pausePlayback()
        } else {
            startPlayback()
        }
    }

    private func startPlayback() {
        do {
            // Construct file URL from recordings directory and filename
            let fileURL = audioService.recordingsDirectory.appendingPathComponent(recording.fileName)

            // Create temporary metadata for playback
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

            try audioService.startPlayback(metadata: metadata)
            isPlaying = true

            // Start timer to update progress
            startProgressTimer()
        } catch {}
    }

    private func pausePlayback() {
        audioService.pausePlayback()
        isPlaying = false
        stopProgressTimer()
    }

    private func stopPlayback() {
        audioService.stopPlayback()
        isPlaying = false
        currentTime = 0
        stopProgressTimer()
    }

    private func startProgressTimer() {
        stopProgressTimer() // Clear any existing timer

        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            Task { @MainActor in
                if audioService.state == .playing {
                    currentTime = audioService.playbackTime

                    // Check if playback completed
                    if currentTime >= recording.duration - 0.1 {
                        stopPlayback()
                    }
                } else if audioService.state == .idle {
                    // Playback ended naturally
                    stopPlayback()
                }
            }
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func updatePlaybackState() {
        switch audioService.state {
        case .playing: if let currentRecording = audioService.currentRecording,
                          currentRecording.id == recording.id
            {
                isPlaying = true
                currentTime = audioService.playbackTime
                if progressTimer == nil {
                    startProgressTimer()
                }
            } else {
                isPlaying = false
                currentTime = 0
            }
        case .paused: isPlaying = false
            stopProgressTimer()
        case .idle, .recording: isPlaying = false
            currentTime = 0
            stopProgressTimer()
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
        return totalWidth * CGFloat(progress)
    }

    private func languageText(language: String) -> String {
        switch language.lowercased() {
        case "ko", "korean":
            "🇰🇷"
        case "en", "english":
            "🇺🇸"
        default:
            "Auto"
        }
    }

    private func changeLanaguge(for language: String) {
        onLanguageChange?(language)
    }

    @ViewBuilder
    private func languageMenuContent() -> some View {
        if onLanguageChange != nil {
            Section("Common Languages") {
                Button(action: {
                    changeLanaguge(for: "ko")
                }) {
                    HStack {
                        Text("🇰🇷 Korean")
                        Spacer()
                        if detectedLanguage?.lowercased() == "ko" || detectedLanguage?.lowercased() == "korean" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "en")
                }) {
                    HStack {
                        Text("🇺🇸 English")
                        Spacer()
                        if detectedLanguage?.lowercased() == "en" || detectedLanguage?.lowercased() == "english" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "ja")
                }) {
                    HStack {
                        Text("🇯🇵 日本語")
                        Spacer()
                        if detectedLanguage?.lowercased() == "ja" || detectedLanguage?.lowercased() == "japanese" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "zh")
                }) {
                    HStack {
                        Text("🇨🇳 中文")
                        Spacer()
                        if detectedLanguage?.lowercased() == "zh" || detectedLanguage?.lowercased() == "chinese" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }
            }

            Divider()

            Section("Other Languages") {
                Button(action: {
                    changeLanaguge(for: "es")
                }) {
                    HStack {
                        Text("🇪🇸 Español")
                        Spacer()
                        if detectedLanguage?.lowercased() == "es" || detectedLanguage?.lowercased() == "spanish" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "fr")
                }) {
                    HStack {
                        Text("🇫🇷 Français")
                        Spacer()
                        if detectedLanguage?.lowercased() == "fr" || detectedLanguage?.lowercased() == "french" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "de")
                }) {
                    HStack {
                        Text("🇩🇪 Deutsch")
                        Spacer()
                        if detectedLanguage?.lowercased() == "de" || detectedLanguage?.lowercased() == "german" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Button(action: {
                    changeLanaguge(for: "ru")
                }) {
                    HStack {
                        Text("🇷🇺 Русский")
                        Spacer()
                        if detectedLanguage?.lowercased() == "ru" || detectedLanguage?.lowercased() == "russian" {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                }
            }
        }
    }
}
