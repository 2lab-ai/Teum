import XCTest

#if canImport(UIKit)
    import UIKit
    import TeumApple
    import TeumCore

    @MainActor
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

        func testPastePreservesPNGAndDisplayOrderAfterReload() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let manager = MediaManager(fileManager: .default, documentsDirectory: directory)
            let bytes = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 12)).pngData { _ in }
            let note = UUID()
            let second = try await manager.addImageAttachment(to: note, originalData: bytes, displayOrder: 1)
            let first = try await manager.addImageAttachment(to: note, originalData: bytes, displayOrder: 0)
            let reopened = MediaManager(fileManager: .default, documentsDirectory: directory)
            XCTAssertEqual(reopened.getAttachments(for: note).map(\.id), [first.id, second.id])
            let url = try XCTUnwrap(reopened.getMediaFilePath(for: first.id))
            XCTAssertEqual(url.pathExtension, "png")
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }

        func testInvalidImageAndIndexFailureLeaveNoFiles() async throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let manager = MediaManager(fileManager: .default, documentsDirectory: directory)
            let bytes = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).pngData { _ in }
            try FileManager.default.createDirectory(
                at: directory.appendingPathComponent("mediaAttachments.json"), withIntermediateDirectories: true
            )
            for data in [Data([1, 2, 3]), bytes] {
                do {
                    _ = try await manager.addImageAttachment(to: UUID(), originalData: data, displayOrder: 0)
                    XCTFail("Saving should have failed")
                } catch {
                    XCTAssertTrue(manager.mediaAttachments.isEmpty)
                    for subdir in ["Original", "Thumbnails", "Optimized"] {
                        let url = directory.appendingPathComponent("Media/\(subdir)")
                        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: url.path).isEmpty)
                    }
                }
            }
        }
    }
#endif
