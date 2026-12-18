//
//  MediaNoteUseCaseTests.swift
//  ApplicationTests
//
//  Comprehensive tests for MediaNoteUseCase

@testable import TeumCore
@testable import TeumApple
import Foundation
import Testing

// MARK: - Mock Implementations

class MockMediaService: IMediaService {
    var processAndStoreCalled = false
    var deleteMediaCalled = false
    var processedMedia: MediaAttachment?
    var shouldThrowError = false
    var errorToThrow: Error?

    // Mock storage for media attachments
    var mediaAttachments: [UUID: MediaAttachment] = [:]

    func getAttachments(for noteId: UUID) -> [MediaAttachment] {
        mediaAttachments.values.filter { $0.noteId == noteId }
    }

    func processAndStore(media: MediaAttachment, data _: Data) async throws -> MediaAttachment {
        processAndStoreCalled = true

        if shouldThrowError {
            throw errorToThrow ?? MediaNoteError.processingFailed("Mock error")
        }

        // Simulate processing by updating status
        // Create a new MediaAttachment with updated properties since they are immutable
        let processed = MediaAttachment(
            id: media.id,
            noteId: media.noteId,
            type: media.type,
            originalFileName: media.originalFileName,
            thumbnailFileName: media.type == .image
                ? "\(media.originalFileName)_thumb.jpg"
                : "\(media.originalFileName)_thumb.jpg",
            optimizedFileName: media.type == .image ? "\(media.originalFileName)_optimized.jpg" : nil,
            fileSize: media.fileSize,
            width: media.width,
            height: media.height,
            duration: media.duration,
            createdAt: media.createdAt,
            textOverlay: media.textOverlay,
            displayOrder: media.displayOrder,
            processingStatus: .completed
        )

        processedMedia = processed
        mediaAttachments[processed.id] = processed
        return processed
    }

    func deleteMedia(_ media: MediaAttachment) async throws {
        deleteMediaCalled = true

        if shouldThrowError {
            throw errorToThrow ?? MediaNoteError.processingFailed("Mock delete error")
        }

        mediaAttachments.removeValue(forKey: media.id)
    }

    func getMediaURL(for attachment: MediaAttachment, version: MediaVersion) -> URL? {
        URL(string: "file:///mock/\(attachment.id)/\(version)")
    }
}

class MockMediaDomainService: IMediaDomainService {
    func validateAttachment(_ attachment: MediaAttachment) -> MediaValidationResult {
        MediaValidationRules.validateMediaAttachment(attachment)
    }

    func canAddMediaToNote(noteId _: UUID, currentAttachmentCount: Int) -> Bool {
        currentAttachmentCount < MediaValidationRules.maxMediaPerNote
    }

    func sortAttachmentsByDisplayOrder(_ attachments: [MediaAttachment]) -> [MediaAttachment] {
        attachments.sorted { $0.displayOrder < $1.displayOrder }
    }

    func getNextDisplayOrder(for attachments: [MediaAttachment]) -> Int {
        (attachments.map(\.displayOrder).max() ?? -1) + 1
    }

    func updateTextOverlay(for attachment: inout MediaAttachment, text: String?) -> MediaValidationResult {
        attachment.textOverlay = text
        return .success
    }

    func isSupportedFormat(fileName: String, type: MediaAttachment.MediaType) -> Bool {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        switch type {
        case .image:
            return ["jpg", "jpeg", "png", "gif", "heic", "heif"].contains(fileExtension)
        case .video:
            return ["mp4", "mov", "m4v", "avi"].contains(fileExtension)
        }
    }

    func getFileSizeLimit(for type: MediaAttachment.MediaType) -> Int64 {
        switch type {
        case .image:
            MediaValidationRules.maxImageFileSize
        case .video:
            MediaValidationRules.maxVideoFileSize
        }
    }

    func createMediaAttachment(
        noteId: UUID,
        type: MediaAttachment.MediaType,
        metadata: MediaMetadata
    ) -> Result<MediaAttachment, MediaDomainError> {
        let attachment = MediaAttachment(
            noteId: noteId,
            type: type,
            originalFileName: metadata.originalFileName,
            fileSize: metadata.fileSize,
            width: metadata.width,
            height: metadata.height,
            duration: metadata.duration
        )

        let validationResult = MediaValidationRules.validateMediaAttachment(attachment)
        switch validationResult {
        case .success:
            return .success(attachment)
        case let .failure(message):
            return .failure(.validationFailed(message))
        }
    }
}

// Mock logger for testing
class MockLogger: ILogger {
    func debug(_: String) {}
    func info(_: String) {}
    func warning(_: String) {}
    func error(_: String) {}
}

// Define NoteEvent enum for testing
enum NoteEvent: Equatable {
    case mediaAdded(noteId: UUID, mediaId: UUID)
    case mediaUpdated(noteId: UUID, mediaId: UUID)
    case mediaDeleted(noteId: UUID, mediaId: UUID)
    case mediaReordered(noteId: UUID)
}

class MockMediaEventPublisher: IEventPublisher {
    var publishedEvents: [NoteEvent] = []
    var subscriptions: [UUID: (DomainEvent) async -> Void] = [:]

    func publish(_ event: DomainEvent) async {
        // Convert DomainEvent to our test NoteEvent for easier testing
        switch event {
        case let .mediaAdded(noteId, mediaId):
            publishedEvents.append(.mediaAdded(noteId: noteId, mediaId: mediaId))
        case let .mediaUpdated(noteId, mediaId):
            publishedEvents.append(.mediaUpdated(noteId: noteId, mediaId: mediaId))
        case let .mediaDeleted(noteId, mediaId):
            publishedEvents.append(.mediaDeleted(noteId: noteId, mediaId: mediaId))
        case let .mediaReordered(noteId):
            publishedEvents.append(.mediaReordered(noteId: noteId))
        default:
            break
        }
    }

    func subscribe(_ handler: @escaping (DomainEvent) async -> Void) -> UUID {
        let id = UUID()
        subscriptions[id] = handler
        return id
    }

    func unsubscribe(_ subscriptionId: UUID) {
        subscriptions.removeValue(forKey: subscriptionId)
    }
}

class MockNoteRepositoryForMedia: INoteRepository {
    var notes: [UUID: DayNote] = [:]
    var saveCalled = false
    var shouldThrowError = false

    func getAllNotes() async throws -> [DayNote] {
        Array(notes.values)
    }

    func getNotes(for date: Date) async throws -> [DayNote] {
        notes.values.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    func getNotes(from startDate: Date, to endDate: Date) async throws -> [DayNote] {
        notes.values.filter { $0.date >= startDate && $0.date <= endDate }
    }

    func save(_ note: DayNote) async throws -> DayNote {
        if shouldThrowError {
            throw MediaNoteError.noteNotFound
        }
        saveCalled = true
        notes[note.id] = note
        return note
    }

    func update(_ note: DayNote) async throws -> DayNote {
        notes[note.id] = note
        return note
    }

    func delete(_ note: DayNote) async throws {
        notes.removeValue(forKey: note.id)
    }

    func delete(noteId: UUID) async throws {
        notes.removeValue(forKey: noteId)
    }

    func getNote(by id: UUID) async throws -> DayNote? {
        notes[id]
    }

    func searchNotes(query _: String, limit _: Int) async throws -> [DayNote] {
        []
    }

    func getNotesWithReminders() async throws -> [DayNote] {
        []
    }

    func countNotes() async throws -> Int {
        notes.count
    }

    func searchNotes(containing text: String) async throws -> [DayNote] {
        notes.values.filter { $0.text.contains(text) }
    }

    func getNoteCount() async throws -> Int {
        notes.count
    }

    func getNotesWithAudio() async throws -> [DayNote] {
        notes.values.filter { $0.audioRecordingIds?.isEmpty == false }
    }
}

// MARK: - Test Suite

@Suite("MediaNoteUseCase Tests")
struct MediaNoteUseCaseTests {
    func createTestNote(withMediaCount: Int = 0) -> DayNote {
        var note = DayNote(
            text: "Test note"
        )

        for index in 0 ..< withMediaCount {
            let media = MediaAttachment(
                noteId: note.id,
                type: .image,
                originalFileName: "existing_\(index).jpg",
                fileSize: 1024,
                displayOrder: index
            )
            note.mediaAttachments.append(media)
        }

        return note
    }

    // MARK: - Add Media Tests

    @Test("Add media to note successfully")
    func addMediaToNoteSuccess() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        let imageData = Data(repeating: 0, count: 1024 * 1024) // 1MB

        // Act
        let result = try await useCase.addMediaToNote(
            noteId: note.id,
            mediaData: imageData,
            mediaType: .image,
            fileName: "test.jpg"
        )

        // Assert
        #expect(result.noteId == note.id)
        #expect(result.type == .image)
        #expect(result.originalFileName == "test.jpg")
        #expect(result.fileSize == Int64(imageData.count))
        #expect(result.displayOrder == 0)
        #expect(result.processingStatus == .completed)

        #expect(mediaService.processAndStoreCalled)
        #expect(repository.saveCalled)
        #expect(eventPublisher.publishedEvents.count == 1)

        if case let .mediaAdded(noteId, mediaId) = eventPublisher.publishedEvents.first {
            #expect(noteId == note.id)
            #expect(mediaId == result.id)
        } else {
            Issue.record("Expected mediaAdded event")
        }
    }

    @Test("Add media to note with existing media")
    func addMediaToNoteWithExistingMedia() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 3)
        repository.notes[note.id] = note

        let imageData = Data(repeating: 0, count: 1024 * 1024)

        // Act
        let result = try await useCase.addMediaToNote(
            noteId: note.id,
            mediaData: imageData,
            mediaType: .image,
            fileName: "new.jpg"
        )

        // Assert
        #expect(result.displayOrder == 3) // Should be after existing 3 media

        let updatedNote = repository.notes[note.id]!
        #expect(updatedNote.mediaAttachments.count == 4)
    }

    @Test("Add media fails when note not found")
    func addMediaNoteNotFound() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let imageData = Data(repeating: 0, count: 1024)

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.addMediaToNote(
                noteId: UUID(),
                mediaData: imageData,
                mediaType: .image
            )
        }
    }

    @Test("Add media fails when validation fails")
    func addMediaValidationFailure() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        // Create oversized data (>50MB for image)
        let oversizedData = Data(repeating: 0, count: 51 * 1024 * 1024)

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.addMediaToNote(
                noteId: note.id,
                mediaData: oversizedData,
                mediaType: .image
            )
        }
    }

    @Test("Add media fails when too many existing media")
    func addMediaTooManyExisting() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: MediaValidationRules.maxMediaPerNote)
        repository.notes[note.id] = note

        let imageData = Data(repeating: 0, count: 1024)

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.addMediaToNote(
                noteId: note.id,
                mediaData: imageData,
                mediaType: .image
            )
        }
    }

    // MARK: - Paste Media Tests

    @Test("Paste media from clipboard with no media")
    func pasteMediaNoClipboardContent() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.pasteMediaFromClipboard(noteId: note.id)
        }
    }

    // MARK: - Select Media from Library Tests

    @Test("Select media from library successfully")
    func testSelectMediaFromLibrary() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        let selectedMedia = [
            (data: Data(repeating: 0, count: 1024),
             type: MediaAttachment.MediaType.image,
             fileName: "photo1.jpg" as String?),
            (data: Data(repeating: 0, count: 2048),
             type: MediaAttachment.MediaType.image,
             fileName: "photo2.jpg" as String?),
        ]

        // Act
        let result = try await useCase.selectMediaFromLibrary(
            noteId: note.id,
            selectedMedia: selectedMedia
        )

        // Assert
        #expect(result.count == 2)
        #expect(result[0].originalFileName == "photo1.jpg")
        #expect(result[1].originalFileName == "photo2.jpg")
        #expect(eventPublisher.publishedEvents.count == 2)
    }

    @Test("Select media fails when exceeds limit")
    func selectMediaExceedsLimit() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 8)
        repository.notes[note.id] = note

        // Try to add 3 more (would be 11 total, exceeds limit of 10)
        let selectedMedia = [
            (data: Data(repeating: 0, count: 1024), type: MediaAttachment.MediaType.image, fileName: nil as String?),
            (data: Data(repeating: 0, count: 1024), type: MediaAttachment.MediaType.image, fileName: nil as String?),
            (data: Data(repeating: 0, count: 1024), type: MediaAttachment.MediaType.image, fileName: nil as String?),
        ]

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.selectMediaFromLibrary(
                noteId: note.id,
                selectedMedia: selectedMedia
            )
        }
    }

    // MARK: - Update Text Overlay Tests

    @Test("Update text overlay successfully")
    func testUpdateTextOverlay() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 1)
        repository.notes[note.id] = note
        let mediaId = note.mediaAttachments[0].id

        // Act
        let result = try await useCase.updateTextOverlay(
            noteId: note.id,
            mediaId: mediaId,
            text: "New overlay text"
        )

        // Assert
        #expect(result.textOverlay == "New overlay text")
        #expect(eventPublisher.publishedEvents.count == 1)

        if case let .mediaUpdated(noteId, updatedMediaId) = eventPublisher.publishedEvents.first {
            #expect(noteId == note.id)
            #expect(updatedMediaId == mediaId)
        } else {
            Issue.record("Expected mediaUpdated event")
        }
    }

    @Test("Update text overlay fails when media not found")
    func updateTextOverlayMediaNotFound() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.updateTextOverlay(
                noteId: note.id,
                mediaId: UUID(),
                text: "Text"
            )
        }
    }

    @Test("Clear text overlay")
    func clearTextOverlay() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        var note = createTestNote()
        let media = MediaAttachment(
            noteId: note.id,
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024,
            textOverlay: "Existing text"
        )
        note.mediaAttachments.append(media)
        repository.notes[note.id] = note

        // Act
        let result = try await useCase.updateTextOverlay(
            noteId: note.id,
            mediaId: media.id,
            text: nil
        )

        // Assert
        #expect(result.textOverlay == nil)
    }

    // MARK: - Reorder Media Tests

    @Test("Reorder media successfully")
    func testReorderMedia() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 3)
        repository.notes[note.id] = note
        let originalIds = note.mediaAttachments.map(\.id)

        // Reverse the order
        let reorderedIds = Array(originalIds.reversed())

        // Act
        let result = try await useCase.reorderMedia(
            noteId: note.id,
            mediaIds: reorderedIds
        )

        // Assert
        #expect(result.count == 3)
        for (index, media) in result.enumerated() {
            #expect(media.displayOrder == index)
            #expect(media.id == reorderedIds[index])
        }

        #expect(eventPublisher.publishedEvents.count == 1)
        if case let .mediaReordered(noteId) = eventPublisher.publishedEvents.first {
            #expect(noteId == note.id)
        } else {
            Issue.record("Expected mediaReordered event")
        }
    }

    @Test("Reorder media fails with invalid IDs")
    func reorderMediaInvalidIds() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 2)
        repository.notes[note.id] = note

        // Include an ID that doesn't belong to the note
        let invalidIds = [note.mediaAttachments[0].id, UUID()]

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.reorderMedia(
                noteId: note.id,
                mediaIds: invalidIds
            )
        }
    }

    @Test("Reorder media fails with missing IDs")
    func reorderMediaMissingIds() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 3)
        repository.notes[note.id] = note

        // Only provide 2 IDs when there are 3 media
        let partialIds = [note.mediaAttachments[0].id, note.mediaAttachments[1].id]

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.reorderMedia(
                noteId: note.id,
                mediaIds: partialIds
            )
        }
    }

    // MARK: - Delete Media Tests

    @Test("Delete media successfully")
    func testDeleteMedia() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 3)
        repository.notes[note.id] = note
        let mediaToDelete = note.mediaAttachments[1]

        // Act
        try await useCase.deleteMedia(
            noteId: note.id,
            mediaId: mediaToDelete.id
        )

        // Assert
        #expect(mediaService.deleteMediaCalled)

        let updatedNote = repository.notes[note.id]!
        #expect(updatedNote.mediaAttachments.count == 2)
        #expect(!updatedNote.mediaAttachments.contains { $0.id == mediaToDelete.id })

        // Check display orders are updated
        for (index, media) in updatedNote.mediaAttachments.enumerated() {
            #expect(media.displayOrder == index)
        }

        #expect(eventPublisher.publishedEvents.count == 1)
        if case let .mediaDeleted(noteId, mediaId) = eventPublisher.publishedEvents.first {
            #expect(noteId == note.id)
            #expect(mediaId == mediaToDelete.id)
        } else {
            Issue.record("Expected mediaDeleted event")
        }
    }

    @Test("Delete media fails when not found")
    func deleteMediaNotFound() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 1)
        repository.notes[note.id] = note

        // Act & Assert
        await #expect(throws: Error.self) {
            try await useCase.deleteMedia(
                noteId: note.id,
                mediaId: UUID()
            )
        }
    }

    @Test("Delete last media from note")
    func deleteLastMedia() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        let domainService = MockMediaDomainService()
        let eventPublisher = MockMediaEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote(withMediaCount: 1)
        repository.notes[note.id] = note
        let mediaId = note.mediaAttachments[0].id

        // Act
        try await useCase.deleteMedia(
            noteId: note.id,
            mediaId: mediaId
        )

        // Assert
        let updatedNote = repository.notes[note.id]!
        #expect(updatedNote.mediaAttachments.isEmpty)
    }

    // MARK: - Error Handling Tests

    @Test("Handle processing service error")
    func processingServiceError() async throws {
        // Arrange
        let repository = MockNoteRepositoryForMedia()
        let mediaService = MockMediaService()
        mediaService.shouldThrowError = true
        mediaService.errorToThrow = MediaNoteError.processingFailed("Test processing error")

        let domainService = MockMediaDomainService()
        let eventPublisher = MockEventPublisher()

        let useCase = MediaNoteUseCase(
            noteRepository: repository,
            mediaService: mediaService,
            mediaDomainService: domainService,
            eventPublisher: eventPublisher,
            logger: MockLogger()
        )

        let note = createTestNote()
        repository.notes[note.id] = note

        let imageData = Data(repeating: 0, count: 1024)

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await useCase.addMediaToNote(
                noteId: note.id,
                mediaData: imageData,
                mediaType: .image
            )
        }

        // Verify no events were published
        #expect(eventPublisher.publishedEvents.isEmpty)
    }

    @Test("MediaNoteError descriptions")
    func mediaNoteErrorDescriptions() {
        let errors: [(MediaNoteError, String)] = [
            (.noteNotFound, "Note not found"),
            (.mediaNotFound, "Media attachment not found"),
            (.validationFailed("Size too large"), "Validation failed: Size too large"),
            (.noMediaInClipboard, "No media found in clipboard"),
            (.tooManyMedia(max: 10), "Too many media attachments. Maximum allowed: 10"),
            (.invalidMediaOrder, "Invalid media order provided"),
            (.processingFailed("Thumbnail generation failed"), "Media processing failed: Thumbnail generation failed"),
        ]

        for (error, expectedDescription) in errors {
            #expect(error.errorDescription == expectedDescription)
        }
    }
}

/// Records published domain events.
final class MockEventPublisher: IEventPublisher {
    var publishedEvents: [DomainEvent] = []

    func publish(_ event: DomainEvent) async {
        publishedEvents.append(event)
    }

    func subscribe(_: @escaping (DomainEvent) async -> Void) -> UUID {
        UUID()
    }

    func unsubscribe(_: UUID) {}
}
