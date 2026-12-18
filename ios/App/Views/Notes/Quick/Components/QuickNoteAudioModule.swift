import TeumCore
import TeumApple
import SwiftUI

#if !EXTENSION
    /// Audio recording module handling all audio-related functionality
    @MainActor
    struct QuickNoteAudioModule {
        @ObservedObject var state: QuickNoteState
        let audioService: AudioRecordingService
        let dayNoteManager: DayNoteManager
        var onDiscardToastChange: ((Bool, String) -> Void)?

        // MARK: - Recording Control

        func startRecording() async {
            guard state.recordingPhase == .idle, !audioService.isRecording, !state.isSaving else { return }
            state.recordingPhase = .preparingStart
            if !audioService.isPermissionGranted {
                guard await audioService.requestPermission() else {
                    state.clearAudioState()
                    state.showingPermissionDenied = true
                    return
                }
            }

            do {
                try await RecordingIsland.shared.start()
                withAnimation(.easeIn(duration: 0.2)) {
                    state.recordingPhase = .recording
                    state.isRecording = true
                    state.isAnimating = true
                    state.audioRecordingId = UUID()
                }
                RecordingIsland.shared.begin(aborted: recordingFailed) { await stopRecording() }
            } catch AudioRecordingError.permissionDenied {
                state.clearAudioState()
                state.showingPermissionDenied = true
            } catch {
                recordingFailed()
            }
        }

        private func recordingFailed() {
            state.clearAudioState()
            state.showingRecordingError = true
        }

        func stopRecording() async -> RecordingActivityAttributes.Phase {
            guard state.recordingPhase == .recording else { return .failed }
            state.recordingPhase = .finishingEnd
            do {
                try await audioService.stopRecording()
                return handleRecordingComplete()
            } catch {
                recordingFailed()
                return .failed
            }
        }

        // MARK: - Recording Completion

        private func handleRecordingComplete() -> RecordingActivityAttributes.Phase {
            guard let metadata = audioService.currentRecording else {
                recordingFailed()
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
                recordingFailed()
                return .failed
            }

            dayNoteManager.objectWillChange.send()
            _ = dayNoteManager.loadNotes()
            SavedVoiceTranscription.enqueue(fileURL, note: newNote, recording: audioRecording, manager: dayNoteManager)
            withAnimation(.easeOut(duration: 0.2)) { state.clearAudioState() }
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
            SavedVoiceTranscription.enqueue(pending.fileURL, note: note, recording: recording, manager: dayNoteManager)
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
