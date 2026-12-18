//
//  MediaNoteUseCase.swift
//  Application
//
//  L2 Application Layer - Media Note Use Case

import TeumCore
import Foundation

/// Use case for orchestrating media operations on notes
public class MediaNoteUseCase {
    private let noteRepository: INoteRepository
    private let mediaService: IMediaService
    private let mediaDomainService: IMediaDomainService
    private let eventPublisher: IEventPublisher
    private let logger: ILogger

    public init(
        noteRepository: INoteRepository,
        mediaService: IMediaService,
        mediaDomainService: IMediaDomainService,
        eventPublisher: IEventPublisher,
        logger: ILogger
    ) {
        self.noteRepository = noteRepository
        self.mediaService = mediaService
        self.mediaDomainService = mediaDomainService
        self.eventPublisher = eventPublisher
        self.logger = logger
    }

    // MARK: - Add Media to Note

    /// Add media to an existing note
    public func addMediaToNote(
        noteId: UUID,
        mediaData: Data,
        mediaType: MediaAttachment.MediaType,
        fileName: String? = nil
    ) async throws -> MediaAttachment {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Validate media
        let validationResult = MediaValidationRules.validateMedia(
            data: mediaData,
            type: mediaType,
            existingMediaCount: note.mediaAttachments.count
        )

        switch validationResult {
        case .success:
            break
        case let .failure(errorMessage):
            throw MediaNoteError.validationFailed(errorMessage)
        }

        // Create media attachment
        let mediaAttachment = MediaAttachment(
            noteId: noteId,
            type: mediaType,
            originalFileName: fileName ?? generateFileName(for: mediaType),
            fileSize: Int64(mediaData.count),
            displayOrder: note.mediaAttachments.count,
            processingStatus: .pending
        )

        // Process and store media
        let processedMedia = try await mediaService.processAndStore(
            media: mediaAttachment,
            data: mediaData
        )

        // Update note with new media
        var updatedNote = note
        updatedNote.mediaAttachments.append(processedMedia)
        _ = try await noteRepository.save(updatedNote)

        // Publish event
        await eventPublisher.publish(DomainEvent.mediaAdded(noteId: noteId, mediaId: processedMedia.id))

        return processedMedia
    }

    // MARK: - Paste Media from Clipboard

    /// Paste media from clipboard to note
    public func pasteMediaFromClipboard(noteId: UUID) async throws -> [MediaAttachment] {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Get media from pasteboard
        let pasteboardMedia = try extractMediaFromPasteboard()

        guard !pasteboardMedia.isEmpty else {
            throw MediaNoteError.noMediaInClipboard
        }

        var addedMedia: [MediaAttachment] = []

        for (data, type) in pasteboardMedia {
            // Validate each media item
            let validationResult = MediaValidationRules.validateMedia(
                data: data,
                type: type,
                existingMediaCount: note.mediaAttachments.count + addedMedia.count
            )

            switch validationResult {
            case .success:
                let attachment = try await addMediaToNote(
                    noteId: noteId,
                    mediaData: data,
                    mediaType: type
                )
                addedMedia.append(attachment)
            case let .failure(error):
                // Skip invalid media but continue with others
                logger.warning("Skipping invalid media: \(error)")
                continue
            }
        }

        return addedMedia
    }

    // MARK: - Select Media from Library

    /// Process selected media from photo library
    public func selectMediaFromLibrary(
        noteId: UUID,
        selectedMedia: [(data: Data, type: MediaAttachment.MediaType, fileName: String?)]
    ) async throws -> [MediaAttachment] {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Validate total count
        let totalCount = note.mediaAttachments.count + selectedMedia.count
        if totalCount > MediaValidationRules.maxMediaPerNote {
            throw MediaNoteError.tooManyMedia(max: MediaValidationRules.maxMediaPerNote)
        }

        var addedMedia: [MediaAttachment] = []

        for (data, type, fileName) in selectedMedia {
            let attachment = try await addMediaToNote(
                noteId: noteId,
                mediaData: data,
                mediaType: type,
                fileName: fileName
            )
            addedMedia.append(attachment)
        }

        return addedMedia
    }

    // MARK: - Update Text Overlay

    /// Update text overlay for a media attachment
    public func updateTextOverlay(
        noteId: UUID,
        mediaId: UUID,
        text: String?
    ) async throws -> MediaAttachment {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Find the media attachment
        guard let index = note.mediaAttachments.firstIndex(where: { $0.id == mediaId }) else {
            throw MediaNoteError.mediaNotFound
        }

        // Update the text overlay
        var updatedMedia = note.mediaAttachments[index]
        updatedMedia.textOverlay = text

        // Update note
        var updatedNote = note
        updatedNote.mediaAttachments[index] = updatedMedia
        _ = try await noteRepository.save(updatedNote)

        // Publish event
        await eventPublisher.publish(DomainEvent.mediaUpdated(noteId: noteId, mediaId: mediaId))

        return updatedMedia
    }

    // MARK: - Reorder Media

    /// Reorder media attachments in a note
    public func reorderMedia(
        noteId: UUID,
        mediaIds: [UUID]
    ) async throws -> [MediaAttachment] {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Validate all media IDs belong to the note
        let noteMediaIds = Set(note.mediaAttachments.map(\.id))
        let providedIds = Set(mediaIds)

        guard providedIds == noteMediaIds else {
            throw MediaNoteError.invalidMediaOrder
        }

        // Create reordered media array
        var reorderedMedia: [MediaAttachment] = []
        for (index, mediaId) in mediaIds.enumerated() {
            guard var media = note.mediaAttachments.first(where: { $0.id == mediaId }) else {
                throw MediaNoteError.mediaNotFound
            }
            media.displayOrder = index
            reorderedMedia.append(media)
        }

        // Update note
        var updatedNote = note
        updatedNote.mediaAttachments = reorderedMedia
        _ = try await noteRepository.save(updatedNote)

        // Publish event
        await eventPublisher.publish(DomainEvent.mediaReordered(noteId: noteId))

        return reorderedMedia
    }

    // MARK: - Delete Media

    /// Delete media attachment from note
    public func deleteMedia(
        noteId: UUID,
        mediaId: UUID
    ) async throws {
        // Fetch the note
        guard let note = try await noteRepository.getNote(by: noteId) else {
            throw MediaNoteError.noteNotFound
        }

        // Find and remove the media attachment
        guard let index = note.mediaAttachments.firstIndex(where: { $0.id == mediaId }) else {
            throw MediaNoteError.mediaNotFound
        }

        let mediaToDelete = note.mediaAttachments[index]

        // Delete physical files
        try await mediaService.deleteMedia(mediaToDelete)

        // Update note
        var updatedNote = note
        updatedNote.mediaAttachments.remove(at: index)

        // Reorder remaining media
        for (index, media) in updatedNote.mediaAttachments.enumerated() {
            updatedNote.mediaAttachments[index].displayOrder = index
        }

        _ = try await noteRepository.save(updatedNote)

        // Publish event
        await eventPublisher.publish(DomainEvent.mediaDeleted(noteId: noteId, mediaId: mediaId))
    }

    // MARK: - Private Helpers

    private func generateFileName(for type: MediaAttachment.MediaType) -> String {
        let timestamp = Date().timeIntervalSince1970
        let fileExtension = type == .image ? "jpg" : "mp4"
        return "media_\(Int(timestamp)).\(fileExtension)"
    }

    private func extractMediaFromPasteboard() throws -> [(Data, MediaAttachment.MediaType)] {
        // This will be implemented by PasteboardService
        // For now, return empty array
        []
    }
}

// MARK: - Errors

public enum MediaNoteError: LocalizedError {
    case noteNotFound
    case mediaNotFound
    case validationFailed(String)
    case noMediaInClipboard
    case tooManyMedia(max: Int)
    case invalidMediaOrder
    case processingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noteNotFound:
            "Note not found"
        case .mediaNotFound:
            "Media attachment not found"
        case let .validationFailed(reason):
            "Validation failed: \(reason)"
        case .noMediaInClipboard:
            "No media found in clipboard"
        case let .tooManyMedia(max):
            "Too many media attachments. Maximum allowed: \(max)"
        case .invalidMediaOrder:
            "Invalid media order provided"
        case let .processingFailed(reason):
            "Media processing failed: \(reason)"
        }
    }
}
