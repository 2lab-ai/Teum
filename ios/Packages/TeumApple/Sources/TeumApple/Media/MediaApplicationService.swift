//
//  MediaApplicationService.swift
//  Application
//
//  L2 Application Layer - Media Application Service

import Combine
import TeumCore
import Foundation

/// Application service for managing media state and operations
@MainActor
public class MediaApplicationService: ObservableObject {
    @Published public private(set) var processingMedia: [UUID: MediaProcessingState] = [:]
    @Published public private(set) var selectedMedia: [MediaAttachment] = []
    @Published public private(set) var isProcessing: Bool = false
    @Published public private(set) var lastError: Error?

    private let mediaUseCase: MediaNoteUseCase
    private let eventPublisher: IEventPublisher
    private var cancellables = Set<AnyCancellable>()

    public init(
        mediaUseCase: MediaNoteUseCase,
        eventPublisher: IEventPublisher
    ) {
        self.mediaUseCase = mediaUseCase
        self.eventPublisher = eventPublisher
    }

    // MARK: - State Management

    /// Processing state for individual media items
    public struct MediaProcessingState {
        public let mediaId: UUID
        public let status: MediaProcessingStatus
        public let progress: Double
        public let error: Error?

        public init(
            mediaId: UUID,
            status: MediaProcessingStatus,
            progress: Double = 0,
            error: Error? = nil
        ) {
            self.mediaId = mediaId
            self.status = status
            self.progress = progress
            self.error = error
        }
    }

    // MARK: - Media Operations

    /// Add media to note with progress tracking
    public func addMedia(
        to noteId: UUID,
        data: Data,
        type: MediaAttachment.MediaType,
        fileName: String? = nil
    ) async {
        let tempId = UUID()

        // Start processing state
        processingMedia[tempId] = MediaProcessingState(
            mediaId: tempId,
            status: .processing,
            progress: 0.1
        )
        isProcessing = true

        do {
            // Update progress
            processingMedia[tempId] = MediaProcessingState(
                mediaId: tempId,
                status: .processing,
                progress: 0.5
            )

            // Process media
            let attachment = try await mediaUseCase.addMediaToNote(
                noteId: noteId,
                mediaData: data,
                mediaType: type,
                fileName: fileName
            )

            // Complete processing
            processingMedia[tempId] = MediaProcessingState(
                mediaId: attachment.id,
                status: .completed,
                progress: 1.0
            )

            // Add to selected media
            selectedMedia.append(attachment)

            // Clean up after delay
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
                processingMedia.removeValue(forKey: tempId)
            }
        } catch {
            // Handle error
            processingMedia[tempId] = MediaProcessingState(
                mediaId: tempId,
                status: .failed,
                progress: 0,
                error: error
            )
            lastError = error

            // Clean up after delay
            Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000) // 5 seconds
                processingMedia.removeValue(forKey: tempId)
            }
        }

        // Update processing state
        isProcessing = !processingMedia.isEmpty
    }

    /// Paste media from clipboard
    public func pasteFromClipboard(to noteId: UUID) async {
        isProcessing = true
        lastError = nil

        do {
            let pastedMedia = try await mediaUseCase.pasteMediaFromClipboard(noteId: noteId)
            selectedMedia.append(contentsOf: pastedMedia)
        } catch {
            lastError = error
        }

        isProcessing = false
    }

    /// Select media from library
    public func selectFromLibrary(
        noteId: UUID,
        mediaItems: [(data: Data, type: MediaAttachment.MediaType, fileName: String?)]
    ) async {
        isProcessing = true
        lastError = nil

        // Process each item with individual progress tracking
        for (index, item) in mediaItems.enumerated() {
            let tempId = UUID()

            processingMedia[tempId] = MediaProcessingState(
                mediaId: tempId,
                status: .processing,
                progress: Double(index) / Double(mediaItems.count)
            )
        }

        do {
            let addedMedia = try await mediaUseCase.selectMediaFromLibrary(
                noteId: noteId,
                selectedMedia: mediaItems
            )
            selectedMedia.append(contentsOf: addedMedia)
            processingMedia.removeAll()
        } catch {
            lastError = error
            // Mark all as failed
            for key in processingMedia.keys {
                processingMedia[key] = MediaProcessingState(
                    mediaId: key,
                    status: .failed,
                    progress: 0,
                    error: error
                )
            }
        }

        isProcessing = false
    }

    /// Update text overlay for media
    public func updateTextOverlay(
        noteId: UUID,
        mediaId: UUID,
        textOverlay: String?
    ) async {
        do {
            let updatedMedia = try await mediaUseCase.updateTextOverlay(
                noteId: noteId,
                mediaId: mediaId,
                text: textOverlay
            )

            // Update in selected media
            if let index = selectedMedia.firstIndex(where: { $0.id == mediaId }) {
                selectedMedia[index] = updatedMedia
            }
        } catch {
            lastError = error
        }
    }

    /// Reorder media attachments
    public func reorderMedia(
        noteId: UUID,
        mediaIds: [UUID]
    ) async {
        do {
            let reorderedMedia = try await mediaUseCase.reorderMedia(
                noteId: noteId,
                mediaIds: mediaIds
            )
            selectedMedia = reorderedMedia
        } catch {
            lastError = error
        }
    }

    /// Delete media attachment
    public func deleteMedia(
        noteId: UUID,
        mediaId: UUID
    ) async {
        do {
            try await mediaUseCase.deleteMedia(
                noteId: noteId,
                mediaId: mediaId
            )

            // Remove from selected media
            selectedMedia.removeAll { $0.id == mediaId }

            // Remove from processing if exists
            processingMedia.removeValue(forKey: mediaId)
        } catch {
            lastError = error
        }
    }

    // MARK: - State Management

    /// Clear all selected media
    public func clearSelectedMedia() {
        selectedMedia.removeAll()
        processingMedia.removeAll()
        isProcessing = false
        lastError = nil
    }

    /// Load media for a note
    public func loadMediaForNote(_ note: DayNote) {
        selectedMedia = note.mediaAttachments.sorted { $0.displayOrder < $1.displayOrder }
        processingMedia.removeAll()
        isProcessing = false
        lastError = nil
    }

    /// Check if can add more media
    public func canAddMoreMedia(for note: DayNote) -> Bool {
        let totalCount = note.mediaAttachments.count + processingMedia.count
        return totalCount < MediaValidationRules.maxMediaPerNote
    }

    /// Get processing progress
    public var overallProgress: Double {
        guard !processingMedia.isEmpty else { return 1.0 }

        let totalProgress = processingMedia.values
            .map(\.progress)
            .reduce(0, +)

        return totalProgress / Double(processingMedia.count)
    }

    /// Get failed media items
    public var failedMedia: [MediaProcessingState] {
        processingMedia.values.filter { $0.status == .failed }
    }
}
