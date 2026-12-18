import Foundation
import Testing
#if canImport(UIKit)
    import UIKit
#endif
@testable import TeumCore
@testable import TeumApple

#if canImport(UIKit)
    @Suite("MediaManager Image Loading Tests")
    struct MediaManagerImageLoadingTests {
        @Test("Get media URL with stored attachment")
        func getMediaURLWithStoredAttachment() async throws {
            // Setup
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let mediaManager = MediaManager(fileManager: .default, documentsDirectory: tempDir)

            // Create test image
            let image = createTestImage()
            let noteId = UUID()

            // Add image attachment
            let attachment = try await mediaManager.addImageAttachment(to: noteId, image: image)

            // Test: Get URLs for different versions
            let originalURL = mediaManager.getMediaURL(for: attachment, version: .original)
            let thumbnailURL = mediaManager.getMediaURL(for: attachment, version: .thumbnail)
            let optimizedURL = mediaManager.getMediaURL(for: attachment, version: .optimized)

            // Verify URLs exist and files are accessible
            #expect(originalURL != nil, "Original URL should not be nil")
            if let url = originalURL {
                #expect(FileManager.default.fileExists(atPath: url.path), "Original file should exist")
            }

            #expect(thumbnailURL != nil, "Thumbnail URL should not be nil")
            if let url = thumbnailURL {
                #expect(FileManager.default.fileExists(atPath: url.path), "Thumbnail file should exist")
            }

            #expect(optimizedURL != nil, "Optimized URL should not be nil")
            if let url = optimizedURL {
                #expect(FileManager.default.fileExists(atPath: url.path), "Optimized file should exist")
            }

            // Cleanup
            try? FileManager.default.removeItem(at: tempDir)
        }

        @Test("Get media URL with attachment not in storage")
        func getMediaURLWithDetachedAttachment() async throws {
            // Setup
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let mediaManager = MediaManager(fileManager: .default, documentsDirectory: tempDir)

            // Create test image and save it
            let image = createTestImage()
            let noteId = UUID()
            let savedAttachment = try await mediaManager.addImageAttachment(to: noteId, image: image)

            // Create a new attachment object with same ID but not in mediaManager's dictionary
            let detachedAttachment = MediaAttachment(
                id: savedAttachment.id,
                noteId: noteId,
                type: .image,
                originalFileName: savedAttachment.originalFileName,
                thumbnailFileName: savedAttachment.thumbnailFileName,
                optimizedFileName: savedAttachment.optimizedFileName,
                fileSize: savedAttachment.fileSize
            )

            // Test: Should still find the files using fallback mechanisms
            let originalURL = mediaManager.getMediaURL(for: detachedAttachment, version: .original)

            #expect(originalURL != nil, "Should find original file even with detached attachment")
            if let url = originalURL {
                #expect(FileManager.default.fileExists(atPath: url.path), "Original file should exist")
            }

            // Cleanup
            try? FileManager.default.removeItem(at: tempDir)
        }

        @Test("Get media URL with missing filenames falls back to ID-based lookup")
        func getMediaURLFallbackToIDLookup() async throws {
            // Setup
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let mediaManager = MediaManager(fileManager: .default, documentsDirectory: tempDir)

            // Create test image and save it
            let image = createTestImage()
            let noteId = UUID()
            let savedAttachment = try await mediaManager.addImageAttachment(to: noteId, image: image)

            // Create attachment with only ID (simulating incomplete data)
            let incompleteAttachment = MediaAttachment(
                id: savedAttachment.id,
                noteId: noteId,
                type: .image,
                originalFileName: "nonexistent.jpg", // Wrong filename
                fileSize: 1000
            )

            // Test: Should find file using ID-based fallback
            let originalURL = mediaManager.getMediaURL(for: incompleteAttachment, version: .original)

            #expect(originalURL != nil, "Should find file using ID-based fallback")
            if let url = originalURL {
                #expect(FileManager.default.fileExists(atPath: url.path), "File should exist at fallback URL")
            }

            // Cleanup
            try? FileManager.default.removeItem(at: tempDir)
        }

        @Test("Get media URL returns nil for non-existent attachment")
        func getMediaURLReturnsNilForNonExistent() {
            // Setup
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let mediaManager = MediaManager(fileManager: .default, documentsDirectory: tempDir)

            // Create attachment that doesn't exist
            let nonExistentAttachment = MediaAttachment(
                id: UUID(),
                noteId: UUID(),
                type: .image,
                originalFileName: "doesnotexist.jpg",
                fileSize: 1000
            )

            // Test: Should return nil for non-existent files
            let originalURL = mediaManager.getMediaURL(for: nonExistentAttachment, version: .original)
            let thumbnailURL = mediaManager.getMediaURL(for: nonExistentAttachment, version: .thumbnail)

            #expect(originalURL == nil, "Should return nil for non-existent original")
            #expect(thumbnailURL == nil, "Should return nil for non-existent thumbnail")

            // Cleanup
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Helper function to create test image
        private func createTestImage(size: CGSize = CGSize(width: 100, height: 100)) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { context in
                UIColor.blue.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
        }
    }
#endif
