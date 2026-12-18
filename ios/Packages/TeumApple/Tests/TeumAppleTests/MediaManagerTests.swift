import XCTest

#if canImport(UIKit)
    final class MediaManagerTests: XCTestCase {
        func testAddImageAttachmentWritesFiles() async throws {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("MediaManagerTests_\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let manager = MediaManager(fileManager: .default, documentsDirectory: tmp, loadExisting: false)

            // Create a simple 1x1 image
            UIGraphicsBeginImageContext(CGSize(width: 1, height: 1))
            UIColor.red.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: 1, height: 1))
            let img = UIGraphicsGetImageFromCurrentImageContext()!
            UIGraphicsEndImageContext()

            let noteId = UUID()
            let attachment = try await manager.addImageAttachment(to: noteId, image: img)

            // Verify files exist
            let originalURL = manager.getMediaURL(for: attachment, version: .original)!
            XCTAssertTrue(FileManager.default.fileExists(atPath: originalURL.path))
            let thumbURL = manager.getMediaURL(for: attachment, version: .thumbnail)!
            XCTAssertTrue(FileManager.default.fileExists(atPath: thumbURL.path))
            let optimizedURL = manager.getMediaURL(for: attachment, version: .optimized)!
            XCTAssertTrue(FileManager.default.fileExists(atPath: optimizedURL.path))

            // Verify retrieval by note
            let list = manager.getAttachments(for: noteId)
            XCTAssertEqual(list.count, 1)
            XCTAssertEqual(list.first?.id, attachment.id)
        }
    }
#endif
