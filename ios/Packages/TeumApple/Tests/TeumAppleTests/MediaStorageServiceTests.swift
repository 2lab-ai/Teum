//
//  MediaStorageServiceTests.swift
//  TeumAppleTests
//
//  Comprehensive tests for MediaStorageService

@testable import TeumCore
import Foundation
@testable import TeumApple
import Testing

@Suite("MediaStorageService Tests")
struct MediaStorageServiceTests {
    func createTemporaryDirectory() -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaStorageServiceTests_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir
    }

    func cleanupDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    func createTestImageData() -> Data {
        // Create a simple test image data (PNG header)
        var data = Data()
        // PNG signature
        data.append(contentsOf: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        // Add some dummy data
        data.append(Data(repeating: 0xFF, count: 1024))
        return data
    }

    func createTestVideoData() -> Data {
        // Create a simple test video data (MP4 header)
        var data = Data()
        // MP4 ftyp box
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x20]) // Box size
        data.append(contentsOf: [0x66, 0x74, 0x79, 0x70]) // "ftyp"
        // Add some dummy data
        data.append(Data(repeating: 0xFF, count: 2048))
        return data
    }

    // MARK: - Save Media Tests

    @Test("Save media successfully")
    func saveMediaSuccess() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let imageData = createTestImageData()

        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "test.jpg",
            fileSize: Int64(imageData.count)
        )

        // Act
        let url = try await service.saveOriginal(data: imageData, fileName: attachment.originalFileName)

        // Assert
        #expect(FileManager.default.fileExists(atPath: url.path))

        let savedData = try Data(contentsOf: url)
        #expect(savedData == imageData)
    }

    @Test("Save multiple versions of media")
    func saveMultipleVersions() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024
        )

        let originalData = createTestImageData()
        let thumbnailData = Data(repeating: 0xAA, count: 256)
        let optimizedData = Data(repeating: 0xBB, count: 512)

        // Act
        let originalURL = try await service.saveOriginal(data: originalData, fileName: attachment.originalFileName)
        let thumbnailURL = try await service.saveThumbnail(data: thumbnailData, fileName: "\(attachment.id)_thumb.jpg")
        let optimizedURL = try await service.saveOptimized(data: optimizedData, fileName: "\(attachment.id)_optimized.jpg")

        // Assert
        #expect(FileManager.default.fileExists(atPath: originalURL.path))
        #expect(FileManager.default.fileExists(atPath: thumbnailURL.path))
        #expect(FileManager.default.fileExists(atPath: optimizedURL.path))

        #expect(try Data(contentsOf: originalURL) == originalData)
        #expect(try Data(contentsOf: thumbnailURL) == thumbnailData)
        #expect(try Data(contentsOf: optimizedURL) == optimizedData)
    }

    @Test("Save media creates directory structure")
    func saveMediaCreatesDirectories() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let noteId = UUID()

        let attachment = MediaAttachment(
            noteId: noteId,
            type: .video,
            originalFileName: "video.mp4",
            fileSize: 2048
        )

        let videoData = createTestVideoData()

        // Act
        let url = try await service.saveOriginal(data: videoData, fileName: attachment.originalFileName)

        // Assert
        let mediaDir = tempDir.appendingPathComponent("Media")
        #expect(FileManager.default.fileExists(atPath: mediaDir.path))

        // Check that the file is in the Original subdirectory
        #expect(url.path.contains("Media/Original"))
    }

    // MARK: - Retrieve Media Tests

    @Test("Retrieve media successfully")
    func retrieveMediaSuccess() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let imageData = createTestImageData()

        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "test.jpg",
            fileSize: Int64(imageData.count)
        )

        // Save first
        _ = try await service.saveOriginal(data: imageData, fileName: attachment.originalFileName)

        // Act
        let retrievedData = try await service.loadMediaData(fileName: attachment.originalFileName, version: .original)

        // Assert
        #expect(retrievedData == imageData)
    }

    @Test("Retrieve non-existent media throws error")
    func retrieveNonExistentMedia() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Act & Assert
        await #expect(throws: Error.self) {
            _ = try await service.loadMediaData(fileName: "nonexistent.jpg", version: .original)
        }
    }

    @Test("Retrieve different versions")
    func retrieveDifferentVersions() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        let originalData = Data(repeating: 0x11, count: 1024)
        let thumbnailData = Data(repeating: 0x22, count: 256)

        // Save versions
        _ = try await service.saveOriginal(data: originalData, fileName: "photo.jpg")
        _ = try await service.saveThumbnail(data: thumbnailData, fileName: "photo_thumb.jpg")

        // Act
        let retrievedOriginal = try await service.loadMediaData(fileName: "photo.jpg", version: .original)
        let retrievedThumbnail = try await service.loadMediaData(fileName: "photo_thumb.jpg", version: .thumbnail)

        // Assert
        #expect(retrievedOriginal == originalData)
        #expect(retrievedThumbnail == thumbnailData)
    }

    // MARK: - Delete Media Tests

    @Test("Delete media successfully")
    func deleteMediaSuccess() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let imageData = createTestImageData()

        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "test.jpg",
            fileSize: Int64(imageData.count)
        )

        // Save first
        let url = try await service.saveOriginal(data: imageData, fileName: attachment.originalFileName)
        #expect(FileManager.default.fileExists(atPath: url.path))

        // Act
        try await service.deleteMedia(fileName: attachment.originalFileName, version: .original)

        // Assert
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Delete media with all versions")
    func deleteMediaWithAllVersions() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .video,
            originalFileName: "video.mp4",
            thumbnailFileName: "video_thumb.jpg",
            optimizedFileName: "video_optimized.mp4",
            fileSize: 2048
        )

        // Save all versions
        let originalURL = try await service.saveOriginal(data: Data(repeating: 0x11, count: 2048), fileName: attachment.originalFileName)
        let thumbnailURL = try await service.saveThumbnail(data: Data(repeating: 0x22, count: 256), fileName: attachment.thumbnailFileName!)
        let optimizedURL = try await service.saveOptimized(data: Data(repeating: 0x33, count: 1024), fileName: attachment.optimizedFileName!)

        // Verify all exist
        #expect(FileManager.default.fileExists(atPath: originalURL.path))
        #expect(FileManager.default.fileExists(atPath: thumbnailURL.path))
        #expect(FileManager.default.fileExists(atPath: optimizedURL.path))

        // Act
        try await service.deleteAllVersions(attachment: attachment)

        // Assert - all files should be gone
        #expect(!FileManager.default.fileExists(atPath: originalURL.path))
        #expect(!FileManager.default.fileExists(atPath: thumbnailURL.path))
        #expect(!FileManager.default.fileExists(atPath: optimizedURL.path))
    }

    @Test("Delete non-existent media does not throw")
    func deleteNonExistentMedia() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Act - should not throw
        try await service.deleteMedia(fileName: "nonexistent.jpg", version: .original)

        // Assert - no error thrown
        #expect(true) // If we get here, no error was thrown
    }

    // MARK: - Media URL Tests

    @Test("Get media URL")
    func testGetMediaURL() {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Act - get URL without saving (should return nil since file doesn't exist)
        let url = service.getMediaURL(fileName: "test.jpg", version: .original)

        // Assert
        #expect(url == nil)
    }

    @Test("Get media URL for existing file")
    func getMediaURLForExistingFile() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let imageData = createTestImageData()

        // Save file
        _ = try await service.saveOriginal(data: imageData, fileName: "test.jpg")

        // Act
        let url = service.getMediaURL(fileName: "test.jpg", version: .original)

        // Assert
        #expect(url != nil)
        #expect(FileManager.default.fileExists(atPath: url!.path))
    }

    @Test("Get media URLs for all versions")
    func getMediaURLsForAllVersions() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Save different versions
        _ = try await service.saveOriginal(data: Data(repeating: 0x11, count: 1024), fileName: "photo.jpg")
        _ = try await service.saveThumbnail(data: Data(repeating: 0x22, count: 256), fileName: "photo_thumb.jpg")
        _ = try await service.saveOptimized(data: Data(repeating: 0x33, count: 512), fileName: "photo_optimized.jpg")

        // Act
        let originalURL = service.getMediaURL(fileName: "photo.jpg", version: .original)
        let thumbnailURL = service.getMediaURL(fileName: "photo_thumb.jpg", version: .thumbnail)
        let optimizedURL = service.getMediaURL(fileName: "photo_optimized.jpg", version: .optimized)

        // Assert
        #expect(originalURL != nil)
        #expect(thumbnailURL != nil)
        #expect(optimizedURL != nil)
    }

    // MARK: - Storage Size Tests

    @Test("Get total storage size")
    func testGetTotalStorageSize() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        let data1 = Data(repeating: 0x11, count: 1024)
        let data2 = Data(repeating: 0x22, count: 2048)

        // Save some files
        _ = try await service.saveOriginal(data: data1, fileName: "file1.jpg")
        _ = try await service.saveOriginal(data: data2, fileName: "file2.jpg")

        // Act
        let totalSize = try await service.getTotalStorageSize()

        // Assert
        #expect(totalSize >= Int64(data1.count + data2.count))
    }

    // MARK: - File Existence Tests

    @Test("Check file existence")
    func fileExistence() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Act & Assert - file doesn't exist
        #expect(!service.fileExists(fileName: "test.jpg", version: .original))

        // Save file
        _ = try await service.saveOriginal(data: createTestImageData(), fileName: "test.jpg")

        // Act & Assert - file exists
        #expect(service.fileExists(fileName: "test.jpg", version: .original))
    }

    // MARK: - Copy to Storage Tests

    @Test("Copy file to storage")
    func testCopyToStorage() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Create a source file
        let sourceData = createTestImageData()
        let sourceURL = tempDir.appendingPathComponent("source.jpg")
        try sourceData.write(to: sourceURL)

        // Act
        let destinationURL = try await service.copyToStorage(from: sourceURL, fileName: "copied.jpg", version: .original)

        // Assert
        #expect(FileManager.default.fileExists(atPath: destinationURL.path))
        let copiedData = try Data(contentsOf: destinationURL)
        #expect(copiedData == sourceData)
    }

    // MARK: - File Attributes Tests

    @Test("Get file size")
    func testGetFileSize() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)
        let data = createTestImageData()

        // Save file
        _ = try await service.saveOriginal(data: data, fileName: "test.jpg")

        // Act
        let fileSize = try await service.getFileSize(fileName: "test.jpg", version: .original)

        // Assert
        #expect(fileSize == Int64(data.count))
    }

    // MARK: - Cleanup Tests

    @Test("Cleanup orphaned files")
    func testCleanupOrphanedFiles() async throws {
        // Arrange
        let tempDir = createTemporaryDirectory()
        defer { cleanupDirectory(tempDir) }

        let service = MediaStorageService(documentsDirectory: tempDir)

        // Save some files
        _ = try await service.saveOriginal(data: Data(repeating: 0x11, count: 100), fileName: "keep1.jpg")
        _ = try await service.saveOriginal(data: Data(repeating: 0x22, count: 100), fileName: "orphan1.jpg")
        _ = try await service.saveOriginal(data: Data(repeating: 0x33, count: 100), fileName: "keep2.jpg")
        _ = try await service.saveOriginal(data: Data(repeating: 0x44, count: 100), fileName: "orphan2.jpg")

        // Act - cleanup orphaned files
        let validFileNames: Set<String> = ["keep1.jpg", "keep2.jpg"]
        try await service.cleanupOrphanedFiles(validFileNames: validFileNames)

        // Assert
        #expect(service.fileExists(fileName: "keep1.jpg", version: .original))
        #expect(service.fileExists(fileName: "keep2.jpg", version: .original))
        #expect(!service.fileExists(fileName: "orphan1.jpg", version: .original))
        #expect(!service.fileExists(fileName: "orphan2.jpg", version: .original))
    }
}

// MARK: - MediaStorageError

enum MediaStorageError: LocalizedError {
    case saveFailed(String)
    case loadFailed(String)
    case fileNotFound(String)
    case deleteFailed(String)
    case copyFailed(String)
    case attributesFailed(String)

    var errorDescription: String? {
        switch self {
        case let .saveFailed(message):
            "Failed to save media: \(message)"
        case let .loadFailed(message):
            "Failed to load media: \(message)"
        case let .fileNotFound(fileName):
            "File not found: \(fileName)"
        case let .deleteFailed(message):
            "Failed to delete media: \(message)"
        case let .copyFailed(message):
            "Failed to copy file: \(message)"
        case let .attributesFailed(message):
            "Failed to get file attributes: \(message)"
        }
    }
}
