import TeumCore
import Foundation
import TeumApple
import SwiftUI
import UIKit
#if !EXTENSION
#endif

/// Handles saving logic for DayNoteEditor
@MainActor
class EditorSaveHandler: ObservableObject {
    private let draftID = UUID()
    private var currentAudioRecordingId: UUID?
    private let dayNoteManager: DayNoteManager
    private let mediaManager: MediaManager

    init(dayNoteManager: DayNoteManager, mediaManager: MediaManager) {
        self.dayNoteManager = dayNoteManager
        self.mediaManager = mediaManager
    }

    /// Errors that can occur during save operations
    enum SaveError: LocalizedError {
        case audioProcessingFailed(String)
        case fileSizeFailed

        var errorDescription: String? {
            switch self {
            case let .audioProcessingFailed(message):
                "Audio processing failed: \(message)"
            case .fileSizeFailed:
                "Failed to get file size"
            }
        }
    }

    /// Save a note with all its attachments
    func saveNote(
        existingNote: DayNote?,
        date: Date,
        text: String,
        audioFilePath: String?,
        audioDuration: TimeInterval?,
        transcribedText: String?,
        detectedLanguage: String? = nil,
        transcriptionStatus: TranscriptionStatus?,
        mediaAttachments: [MediaAttachment]
    ) async throws -> DayNote {
        var note = existingNote ?? DayNote(id: draftID, date: date, text: "")
        note.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let path = audioFilePath, let duration = audioDuration {
            let ids = try await processAudioRecording(
                noteId: note.id,
                audioPath: path,
                duration: duration,
                transcribedText: transcribedText,
                detectedLanguage: detectedLanguage
            )
            note.audioRecordingIds = ids + (existingNote?.audioRecordingIds ?? []).filter { !ids.contains($0) }
            if let transcriptionStatus { note.transcriptionStatus = transcriptionStatus }
        }
        #if !EXTENSION
            return try await NoteImageSource.save(
                note, drafts: mediaAttachments, manager: mediaManager,
                notes: dayNoteManager, original: existingNote
            )
        #else
            guard dayNoteManager.saveNote(note) else { throw CocoaError(.fileWriteUnknown) }
            return note
        #endif
    }

    private func processAudioRecording(
        noteId: UUID,
        audioPath: String,
        duration: TimeInterval,
        transcribedText: String?,
        detectedLanguage: String? = nil
    ) async throws -> [UUID] {
        let audioURL = URL(fileURLWithPath: audioPath)
        let recordingId = currentAudioRecordingId ?? UUID()

        #if !EXTENSION
            if currentAudioRecordingId == nil {
                // Validate audio file exists
                guard FileManager.default.fileExists(atPath: audioPath) else {
                    throw SaveError.audioProcessingFailed("Audio file not found at path: \(audioPath)")
                }

                // Get file size with error handling
                let fileSize: Int64
                do {
                    fileSize = try getFileSize(at: audioPath)
                } catch {
                    // Use 0 as fallback if we can't get file size
                    MonoLogger.userInterface.warning("⚠️ Warning: Could not get audio file size: \(error.localizedDescription)")
                    fileSize = 0
                }

                // Create and save new recording
                let audioRecording = AudioRecording(
                    id: recordingId,
                    noteId: noteId,
                    fileName: audioURL.lastPathComponent,
                    duration: duration,
                    fileSize: fileSize,
                    transcription: transcribedText,
                    transcriptionLanguage: detectedLanguage ?? Locale.current.language.languageCode?.identifier
                )

                // Note: saveAudioRecordingDirectly doesn't throw, but we should validate it succeeded
                dayNoteManager.saveAudioRecordingDirectly(audioRecording)

                // Verify the recording was saved
                if !dayNoteManager.loadAudioRecordings().contains(where: { $0.id == recordingId }) {
                    throw SaveError.audioProcessingFailed("Failed to save audio recording - verification failed")
                }
                currentAudioRecordingId = recordingId
            } else {
                // Update existing recording with transcription
                do {
                    try updateExistingRecording(
                        recordingId: recordingId,
                        noteId: noteId,
                        transcribedText: transcribedText,
                        detectedLanguage: detectedLanguage
                    )
                } catch {
                    throw SaveError.audioProcessingFailed("Failed to update audio recording: \(error.localizedDescription)")
                }
            }
        #endif

        return [recordingId]
    }

    #if !EXTENSION
        private func updateExistingRecording(
            recordingId: UUID,
            noteId: UUID,
            transcribedText: String?,
            detectedLanguage: String? = nil
        ) throws {
            guard let existingRecording = dayNoteManager
                .loadAudioRecordings()
                .first(where: { $0.id == recordingId })
            else {
                throw SaveError.audioProcessingFailed("Audio recording with ID \(recordingId) not found")
            }

            var updatedRecording = existingRecording
            updatedRecording.noteId = noteId
            updatedRecording.transcription = transcribedText
            updatedRecording.transcriptionLanguage = detectedLanguage ?? existingRecording.transcriptionLanguage

            // Note: saveAudioRecordingDirectly doesn't throw, but we should validate it succeeded
            dayNoteManager.saveAudioRecordingDirectly(updatedRecording)

            // Verify the recording was updated
            guard let saved = dayNoteManager.loadAudioRecordings().first(where: { $0.id == recordingId }),
                  saved.transcription == transcribedText,
                  saved.transcriptionLanguage == updatedRecording.transcriptionLanguage else
            {
                throw SaveError.audioProcessingFailed("Failed to update audio recording - verification failed")
            }
        }

    #endif

    private func getFileSize(at path: String) throws -> Int64 {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            guard let fileSize = attributes[.size] as? Int64 else {
                throw SaveError.fileSizeFailed
            }
            return fileSize
        } catch {
            if error is SaveError {
                throw error
            }
            throw SaveError.audioProcessingFailed("Failed to get file attributes: \(error.localizedDescription)")
        }
    }

    func setCurrentAudioRecordingId(_ id: UUID?) {
        currentAudioRecordingId = id
    }
}
