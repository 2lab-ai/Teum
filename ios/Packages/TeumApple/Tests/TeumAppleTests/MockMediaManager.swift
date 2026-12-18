@testable import TeumApple
import TeumCore
import Foundation

// MARK: - Mock Media Manager

class MockMediaManager: IMediaManager {
    private var mediaFiles: [UUID: MockMediaFile] = [:]
    var mediaAttachments: [UUID: MediaAttachment] = [:]

    struct MockMediaFile {
        let id: UUID
        let fileName: String
        let mimeType: String
        let fileSize: Int64
        let createdAt: Date
    }

    func addMediaFile(
        id: UUID,
        fileName: String,
        mimeType: String,
        fileSize: Int64,
        createdAt: Date
    ) {
        mediaFiles[id] = MockMediaFile(
            id: id,
            fileName: fileName,
            mimeType: mimeType,
            fileSize: fileSize,
            createdAt: createdAt
        )

        // Also create a MediaAttachment for it
        let type: MediaAttachment.MediaType = mimeType.starts(with: "video") ? .video : .image
        let attachment = MediaAttachment(
            id: id,
            noteId: UUID(), // Mock note ID
            type: type,
            originalFileName: fileName,
            thumbnailFileName: nil,
            optimizedFileName: nil,
            fileSize: fileSize,
            width: type == .image ? 1920 : nil,
            height: type == .image ? 1080 : nil,
            duration: type == .video ? 60.0 : nil,
            createdAt: createdAt
        )
        mediaAttachments[id] = attachment
    }

    func addMediaAttachment(_ attachment: MediaAttachment) {
        mediaAttachments[attachment.id] = attachment
    }

    func getAttachments(for _: UUID) -> [MediaAttachment] {
        // For testing, just return all attachments
        Array(mediaAttachments.values)
    }

    func getMediaURL(for attachment: MediaAttachment, version _: MediaVersion) -> URL? {
        // Return a mock URL
        let tempDir = FileManager.default.temporaryDirectory
        let mediaDir = tempDir.appendingPathComponent("MockMedia")
        return mediaDir.appendingPathComponent(attachment.originalFileName)
    }

    func getMediaFilePath(for mediaId: UUID) -> URL? {
        guard let media = mediaFiles[mediaId] else { return nil }

        // Create a mock URL path
        let tempDir = FileManager.default.temporaryDirectory
        let mediaDir = tempDir.appendingPathComponent("MockMedia")
        let fileURL = mediaDir.appendingPathComponent(media.fileName)

        // Create the directory and file if needed
        try? FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        // Write mock data to make the file exist
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let mockData = Data(repeating: 0, count: Int(media.fileSize))
            try? mockData.write(to: fileURL)

            // Set creation date attribute
            try? FileManager.default.setAttributes(
                [.creationDate: media.createdAt],
                ofItemAtPath: fileURL.path
            )
        }

        return fileURL
    }

    func saveMediaAttachments() {
        // No-op for testing
    }
}
