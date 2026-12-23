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
                transcription: audioService.savedPreview.isEmpty ? nil : audioService.savedPreview
            )

            dayNoteManager.saveAudioRecordingDirectly(audioRecording)

            let newNote = DayNote(
                id: noteID,
                date: Date(),
                text: "",
                audioRecordingIds: [metadata.id],
                transcriptionStatus: .pending
            )

            guard FileManager.default.fileExists(atPath: fileURL.path),
                  dayNoteManager.loadAudioRecordings().contains(where: { $0.id == metadata.id }),
                  dayNoteManager.saveNote(newNote) else {
                recordingFailed()
                return .failed
            }

            audioService.keep(metadata)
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
                text: "",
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

    /// Puts the takes that a crash or an empty battery cut off into notes, at the time they were made.
    @MainActor
    enum InterruptedRecordings {
        enum Result: Equatable { case nothing, saved, failed }

        static func save(from audio: AudioRecordingService, to manager: DayNoteManager) async -> Result {
            var (takes, failed) = await audio.interruptedRecordings()
            var saved = 0
            for take in takes {
                // The app can also die between the recording's row, the note and the removal of the copy.
                let row = manager.loadAudioRecordings().first { $0.fileName == take.fileName }
                if let row, manager.loadAllNotes(includeDeleted: true).contains(where: { $0.audioRecordingIds?.contains(row.id) == true }) {
                    audio.keep(take)
                    continue
                }
                let recording = row ?? AudioRecording(id: take.id, noteId: UUID(), fileName: take.fileName, duration: take.duration,
                                                      fileSize: take.fileSize, createdAt: take.createdAt)
                let note = DayNote(id: recording.noteId, date: take.createdAt, text: "", audioRecordingIds: [recording.id],
                                   transcriptionStatus: .pending)
                if row == nil { manager.saveAudioRecordingDirectly(recording) }
                guard manager.loadAudioRecordings().contains(where: { $0.id == recording.id }), manager.saveNote(note) else {
                    failed += 1
                    continue
                }
                audio.keep(take)
                saved += 1
                SavedVoiceTranscription.enqueue(audio.audioFileURL(for: take), note: note, recording: recording, manager: manager)
            }
            if saved > 0 {
                manager.objectWillChange.send()
                _ = manager.loadNotes()
            }
            return failed > 0 ? .failed : saved > 0 ? .saved : .nothing
        }
    }

    /// The saved note owns the result. A subsequent take or dismissal cannot cancel it.
    @MainActor
    enum SavedVoiceTranscription {
        private static var tail: Task<Void, Never>?
        private static var queued: Set<UUID> = []

        static func isQueued(_ note: DayNote) -> Bool {
            guard let id = note.audioRecordingIds?.first else { return false }
            return queued.contains(id)
        }

        static func enqueue(_ url: URL, note: DayNote, recording: AudioRecording, manager: DayNoteManager) {
            guard url.lastPathComponent == recording.fileName, queued.insert(recording.id).inserted else { return }
            let job = VoiceTranscriptionJob(note: note, recording: recording)
            let previous = tail
            tail = Task {
                defer { queued.remove(recording.id) }
                await previous?.value
                let result = try? await SpeechRecognitionService.shared.transcribeAudioFile(at: url)
                guard let latest = manager.loadNotes().first(where: { $0.id == note.id }),
                      let audio = manager.audioRecordings(for: note.id).first(where: { $0.id == recording.id }),
                      let update = job.resolve(note: latest, audio: audio, result: result) else { return }
                var updated = update.note
                if result != nil {
                    manager.saveAudioRecordingDirectly(update.audio)
                    if manager.loadAudioRecordings().first(where: { $0.id == audio.id })?.transcription != update.audio.transcription,
                       latest.audioRecordingIds?.first == audio.id {
                        updated.transcriptionStatus = .failed
                    }
                }
                manager.saveNote(updated)
            }
        }
    }
#endif
