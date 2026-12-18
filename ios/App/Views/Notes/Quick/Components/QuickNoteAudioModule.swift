import AVFoundation
import TeumCore
import TeumApple
import SwiftUI
#if canImport(AVFAudio)
    import AVFAudio
#endif

#if !EXTENSION
    /// Audio recording module handling all audio-related functionality
    struct QuickNoteAudioModule {
        @ObservedObject var state: QuickNoteState
        let audioService: AudioRecordingService
        let dayNoteManager: DayNoteManager
        var onDiscardToastChange: ((Bool, String) -> Void)?

        // MARK: - Recording Control

        func startRecording() async {
            // Prevent re-entry if already in a non-idle state
            guard state.recordingPhase == .idle, audioService.state == .idle else { return }

            if audioService.isPermissionGranted {
                // Show spinner immediately before blocking operation
                await MainActor.run {
                    withAnimation(.easeIn(duration: 0.2)) {
                        state.recordingPhase = .preparingStart
                    }
                }

                // Allow UI to render the spinner before blocking
                await Task.yield()

                do {
                    try await RecordingIsland.shared.start()
                    await MainActor.run {
                        withAnimation(.easeIn(duration: 0.2)) {
                            state.recordingPhase = .recording
                            state.isRecording = true
                            state.isAnimating = true
                            state.audioRecordingId = UUID()
                        }
                        RecordingIsland.shared.begin(aborted: { state.clearAudioState() }) { await stopRecording() }
                    }
                } catch {
                    await MainActor.run {
                        withAnimation(.easeOut(duration: 0.2)) {
                            state.recordingPhase = .idle
                        }
                    }
                }
            } else {
                await checkAndRequestPermission()
            }
        }

        func stopRecording() async -> RecordingActivityAttributes.Phase {
            // Prevent re-entry if already finishing
            guard state.recordingPhase == .recording else { return .failed }

            // Show spinner immediately before blocking operation
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.2)) {
                    state.recordingPhase = .finishingEnd
                }
            }

            // Allow UI to render the spinner before blocking
            await Task.yield()

            // Wait for stopRecording to complete - metadata will be ready after this
            do {
                try await audioService.stopRecording()
                return await handleRecordingComplete()
            } catch {
                await MainActor.run { state.clearAudioState() }
                return .failed
            }
        }

        // MARK: - Permission Handling

        /// Called when the service does not (yet) know the microphone is allowed. The first
        /// recording asks; an already-granted permission (e.g. switched on in iOS Settings) is
        /// picked up. Either way the recording then starts. Denied shows the settings alert.
        private func checkAndRequestPermission() async {
            let denied: Bool = if #available(iOS 17.0, *) {
                AVAudioApplication.shared.recordPermission == .denied
            } else {
                AVAudioSession.sharedInstance().recordPermission == .denied
            }
            if denied {
                await MainActor.run { state.showingPermissionDenied = true }
            } else if await audioService.requestPermission() {
                await startRecording()
            }
        }

        // MARK: - Recording Completion

        private func handleRecordingComplete() async -> RecordingActivityAttributes.Phase {
            guard let metadata = audioService.currentRecording else {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.2)) {
                        state.recordingPhase = .idle
                        state.isRecording = false
                        state.isAnimating = false
                    }
                }
                return .failed
            }

            let fileURL = audioService.audioFileURL(for: metadata)

            // Always persist the take first, including short or silent recordings.
            let noteID = state.audioRecordingId ?? UUID()
            let audioRecording = AudioRecording(
                id: metadata.id,
                noteId: noteID,
                fileName: metadata.fileName,
                duration: metadata.duration,
                fileSize: metadata.fileSize,
                createdAt: metadata.createdAt,
                transcription: nil
            )

            dayNoteManager.saveAudioRecordingDirectly(audioRecording)

            let newNote = DayNote(
                id: noteID,
                date: Date(),
                text: "🎙️ Voice note",
                audioRecordingIds: [metadata.id],
                transcriptionStatus: .pending
            )

            guard FileManager.default.fileExists(atPath: fileURL.path),
                  dayNoteManager.loadAudioRecordings().contains(where: { $0.id == metadata.id }),
                  dayNoteManager.saveNote(newNote) else {
                await MainActor.run { state.clearAudioState() }
                return .failed
            }

            // Immediate UI refresh
            await MainActor.run {
                dayNoteManager.objectWillChange.send()
                _ = dayNoteManager.loadNotes()
            }

            await SavedVoiceTranscription.enqueue(fileURL, note: newNote, recording: audioRecording, manager: dayNoteManager)

            // Reset recording UI state
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    state.recordingPhase = .idle
                    state.isRecording = false
                    state.isAnimating = false
                }
                state.clearAudioState()
            }
            return .saved
        }

        // MARK: - Commit pending discard (Undo)

        func commitPendingDiscard() async {
            guard let pending = state.pendingDiscard else { return }
            // Build models and persist
            let noteId = UUID()
            let recording = AudioRecording(
                id: pending.id,
                noteId: noteId,
                fileName: pending.fileName,
                duration: pending.duration,
                fileSize: pending.fileSize,
                createdAt: pending.createdAt,
                transcription: nil
            )
            dayNoteManager.saveAudioRecordingDirectly(recording)
            let note = DayNote(
                id: noteId,
                date: Date(),
                text: "🎙️ Voice note",
                audioRecordingIds: [pending.id],
                transcriptionStatus: .pending
            )
            dayNoteManager.saveNote(note)
            await MainActor.run {
                withAnimation { state.showDiscardToast = false }
                onDiscardToastChange?(false, "")
                state.pendingDiscard = nil
            }
            await SavedVoiceTranscription.enqueue(pending.fileURL, note: note, recording: recording, manager: dayNoteManager)
        }
    }

    /// The saved note owns the result. A subsequent take or dismissal cannot cancel it.
    @MainActor
    enum SavedVoiceTranscription {
        private static var tail: Task<Void, Never>?

        static func enqueue(_ url: URL, note: DayNote, recording: AudioRecording, manager: DayNoteManager) {
            let previous = tail
            tail = Task {
                await previous?.value
                let result = try? await SpeechRecognitionService.shared.transcribeAudioFile(at: url)
                // Avoid reviving a deleted note, replacing an edit or reattaching a removed take.
                guard var latest = manager.loadNotes().first(where: { $0.id == note.id }),
                      latest.audioRecordingIds?.contains(recording.id) == true,
                      var audio = manager.audioRecordings(for: note.id).first(where: { $0.id == recording.id }),
                      audio.fileName == url.lastPathComponent else { return }
                if let result {
                    audio.transcription = result.text
                    audio.transcriptionLanguage = result.detectedLanguage
                    manager.saveAudioRecordingDirectly(audio)
                    if latest.text == note.text, latest.text.isEmpty || latest.text == "🎙️ Voice note" {
                        latest.text = result.text
                    }
                    latest.transcriptionStatus = .completed
                } else {
                    latest.transcriptionStatus = .failed
                }
                manager.saveNote(latest)
            }
        }
    }
#endif
