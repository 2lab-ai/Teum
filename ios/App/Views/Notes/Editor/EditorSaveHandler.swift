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
        case mediaProcessingFailed(String)
        case fileSizeFailed

        var errorDescription: String? {
            switch self {
            case let .audioProcessingFailed(message):
                "Audio processing failed: \(message)"
            case let .mediaProcessingFailed(message):
                "Media processing failed: \(message)"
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
        let noteId = existingNote?.id ?? UUID()
        var audioRecordingIds: [UUID]?
        var saveErrors: [Error] = []

        // Handle audio recording with error handling
        if let audioPath = audioFilePath,
           let duration = audioDuration
        {
            do {
                audioRecordingIds = try await processAudioRecording(
                    noteId: noteId,
                    audioPath: audioPath,
                    duration: duration,
                    transcribedText: transcribedText,
                    detectedLanguage: detectedLanguage
                )
            } catch {
                // Log error but don't fail the entire save operation
                MonoLogger.userInterface.warning("⚠️ Audio processing error: \(error.localizedDescription)")
                saveErrors.append(error)
                // Continue with save without audio if processing fails
                audioRecordingIds = nil
            }
        }

        // Handle media attachments
        #if !EXTENSION
            let finalMediaIds: [UUID]?
            do {
                finalMediaIds = try await processMediaAttachments(
                    noteId: noteId,
                    attachments: mediaAttachments
                )
            } catch {
                // Log error but continue with save
                MonoLogger.userInterface.warning("⚠️ Media processing error: \(error.localizedDescription)")
                saveErrors.append(error)
                // Keep existing media IDs if processing fails
                let existingIds = mediaAttachments.compactMap { attachment -> UUID? in
                    // Only keep IDs of attachments that already exist
                    if attachment.localPath == nil {
                        return attachment.id
                    }
                    return nil
                }
                finalMediaIds = existingIds.isEmpty ? nil : existingIds
            }
        #else
            let finalMediaIds: [UUID]? = nil
        #endif

        // Create the note even if some attachments failed
        let note = DayNote(
            id: noteId,
            date: date,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            audioRecordingIds: audioRecordingIds,
            transcriptionStatus: audioFilePath != nil ? transcriptionStatus : nil,
            mediaAttachmentIds: finalMediaIds
        )

        // If there were non-critical errors, log them but still return the note
        if !saveErrors.isEmpty {
            MonoLogger.userInterface.warning("⚠️ Note saved with \(saveErrors.count) non-critical error(s)")
            for error in saveErrors {
                MonoLogger.userInterface.warning("  - \(error.localizedDescription)")
            }
        }

        return note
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
                currentAudioRecordingId = recordingId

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

            let updatedRecording = AudioRecording(
                id: recordingId,
                noteId: noteId,
                fileName: existingRecording.fileName,
                duration: existingRecording.duration,
                fileSize: existingRecording.fileSize,
                transcription: transcribedText,
                transcriptionLanguage: detectedLanguage ?? existingRecording.transcriptionLanguage ?? Locale.current.language.languageCode?.identifier
            )

            // Note: saveAudioRecordingDirectly doesn't throw, but we should validate it succeeded
            dayNoteManager.saveAudioRecordingDirectly(updatedRecording)

            // Verify the recording was updated
            if let saved = dayNoteManager.loadAudioRecordings().first(where: { $0.id == recordingId }),
               saved.transcription != transcribedText
            {
                throw SaveError.audioProcessingFailed("Failed to update audio recording - verification failed")
            }
        }

        private func processMediaAttachments(
            noteId: UUID,
            attachments: [MediaAttachment]
        ) async throws -> [UUID]? {
            guard !attachments.isEmpty else { return nil }

            var savedIds: [UUID] = []
            var processingErrors: [Error] = []

            for attachment in attachments {
                if let localPath = attachment.localPath {
                    // Process new attachment
                    do {
                        // Validate file exists
                        guard FileManager.default.fileExists(atPath: localPath) else {
                            throw SaveError.mediaProcessingFailed("Media file not found at path: \(localPath)")
                        }

                        let imageData = try Data(contentsOf: URL(fileURLWithPath: localPath))

                        guard let uiImage = UIImage(data: imageData) else {
                            throw SaveError.mediaProcessingFailed("Failed to create image from data at path: \(localPath)")
                        }

                        // Save new attachment
                        let savedAttachment = try await mediaManager.addImageAttachment(
                            to: noteId,
                            image: uiImage
                        )
                        savedIds.append(savedAttachment.id)
                    } catch {
                        // Log individual attachment error but continue processing others
                        MonoLogger.userInterface.warning("⚠️ Failed to process media attachment at \(localPath): \(error.localizedDescription)")
                        processingErrors.append(error)
                        // Don't add this attachment to savedIds
                    }
                } else {
                    // Keep existing attachment ID (already saved)
                    savedIds.append(attachment.id)
                }
            }

            // If all new attachments failed to process, throw an error
            if !processingErrors.isEmpty, savedIds.isEmpty {
                throw SaveError.mediaProcessingFailed("All media attachments failed to process. \(processingErrors.count) error(s) occurred.")
            }

            // Log warnings for partial failures
            if !processingErrors.isEmpty, !savedIds.isEmpty {
                MonoLogger.userInterface.warning("⚠️ \(processingErrors.count) of \(attachments.count) media attachments failed to process")
            }

            return savedIds.isEmpty ? nil : savedIds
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
