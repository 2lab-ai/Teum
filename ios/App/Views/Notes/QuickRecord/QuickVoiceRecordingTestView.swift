//
//  QuickVoiceRecordingTestView.swift
//  App
//
//  Test UI for Quick Voice Recording overlay

import TeumCore
import TeumApple
import SwiftUI

struct QuickVoiceRecordingTestView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var dayNoteManager: DayNoteManager
    @EnvironmentObject private var container: AppContainer

    // Recording state
    @State private var isRecording = false
    @State private var isPaused = false
    @State private var recordingTime: TimeInterval = 0
    @State private var isTranscribing = false
    @State private var transcription: String = ""

    // Services
    @StateObject private var audioService = AudioRecordingService.shared
    @State private var transcriptionCoordinator: TranscriptionCoordinator?

    // Waveform
    @State private var waveformAmplitudes: [CGFloat] = Array(repeating: 0.1, count: 36)

    var body: some View {
        ZStack {
            // Backdrop: blur + light dim
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.12).ignoresSafeArea())

            // Floating card-like overlay
            VStack(spacing: 16) {
                header

                if isTranscribing {
                    transcribingView
                } else {
                    waveform
                    timerAndState
                    controls
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemBackground).opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
            .padding(.horizontal, 20)
        }
        .onAppear {
            transcriptionCoordinator = container.makeTranscriptionCoordinator()
            // Auto-start recording for test convenience
            startRecording()
        }
        .onChange(of: audioService.recordingTime) { _, newValue in
            recordingTime = newValue
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: { dismiss() }) {
                Text("[X]")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .tint(.primary)

            Spacer()

            Text("Quick Voice Recording")
                .font(.headline)

            Spacer()

            // Trash to discard immediately
            Button(action: discard) {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .padding(8)
                    .background(Color.red.opacity(0.1), in: Circle())
            }
            .tint(.red)
            .disabled(isTranscribing)
        }
    }

    private var waveform: some View {
        HStack(spacing: 3) {
            ForEach(0 ..< waveformAmplitudes.count, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 2)
                    .fill(isPaused ? Color.orange.opacity(0.7) : Color.red.opacity(0.8))
                    .frame(width: 4, height: 14 + waveformAmplitudes[idx] * 36)
                    .animation(.easeInOut(duration: 0.1), value: waveformAmplitudes[idx])
            }
        }
        .frame(height: 70)
        .onAppear(perform: animateWaveform)
    }

    private var timerAndState: some View {
        VStack(spacing: 4) {
            Text(formatTime(recordingTime))
                .font(.system(size: 32, weight: .medium, design: .monospaced))
            Text(isPaused ? "PAUSED" : (isRecording ? "RECORDING" : "READY"))
                .font(.caption)
                .foregroundColor(isPaused ? .orange : (isRecording ? .red : .secondary))
                .tracking(2)
        }
    }

    private var controls: some View {
        HStack(spacing: 18) {
            // Pause/Resume
            Button(action: togglePause) {
                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.orange)
                    .frame(width: 56, height: 56)
                    .background(Color.orange.opacity(0.15), in: Circle())
            }
            .disabled(!isRecording || isTranscribing)

            // Stop → then transcribe + save
            Button(action: stopRecording) {
                ZStack {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 84, height: 84)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white)
                        .frame(width: 26, height: 26)
                }
            }
            .shadow(radius: 8)
            .disabled(!isRecording || isTranscribing)

            // Save (enabled after transcription)
            Button(action: saveNote) {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 56, height: 56)
                    .background(Color.blue, in: Circle())
            }
            .opacity(transcription.isEmpty ? 0.4 : 1)
            .disabled(transcription.isEmpty || isTranscribing)
        }
    }

    private var transcribingView: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(.blue)
            Text("Transcribing…")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 12)
    }

    // MARK: - Actions

    private func startRecording() {
        Task {
            do {
                try await audioService.startRecording()
                await MainActor.run {
                    isRecording = true
                    isPaused = false
                }
            } catch {
                MonoLogger.app.error("[QuickVoiceTest] startRecording failed: \(error)")
            }
        }
    }

    private func stopRecording() {
        Task {
            do {
                try await audioService.stopRecording()
                await MainActor.run {
                    isRecording = false
                    isPaused = false
                    isTranscribing = true
                }
                let urlFromMain: URL? = await MainActor.run(resultType: URL?.self) { audioService.currentRecording?.fileURL }
                if let url = urlFromMain, let coordinator = transcriptionCoordinator {
                    try await coordinator.start(url: url, forceLanguage: nil)
                    // Poll for completion briefly
                    while coordinator.state != .completed {
                        if case .failed = coordinator.state { break }
                        try await Task.sleep(nanoseconds: 120_000_000)
                    }
                    await MainActor.run {
                        transcription = coordinator.text ?? ""
                        isTranscribing = false
                    }
                } else {
                    await MainActor.run { isTranscribing = false }
                }
            } catch {
                MonoLogger.app.error("[QuickVoiceTest] stopRecording failed: \(error)")
                await MainActor.run {
                    isRecording = false
                    isTranscribing = false
                }
            }
        }
    }

    private func togglePause() {
        if isPaused {
            audioService.resumeRecording()
            isPaused = false
        } else {
            audioService.pauseRecording()
            isPaused = true
        }
    }

    private func saveNote() {
        let text = transcription.isEmpty ? "[Quick Voice Recording]" : transcription
        let note = DayNote(id: UUID(), date: Date(), text: text)
        dayNoteManager.saveNote(note)
        dismiss()
    }

    private func discard() {
        // Simply dismiss in test UI
        dismiss()
    }

    // MARK: - Helpers

    private func animateWaveform() {
        guard isRecording, !isPaused, !isTranscribing else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            for index in 0 ..< waveformAmplitudes.count {
                waveformAmplitudes[index] = CGFloat.random(in: 0.1 ... 1.0)
            }
            animateWaveform()
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
