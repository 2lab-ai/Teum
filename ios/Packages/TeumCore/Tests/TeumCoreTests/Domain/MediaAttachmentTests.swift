@testable import TeumCore
import Foundation
import Testing

@Suite("MediaAttachment Tests")
struct MediaAttachmentTests {
    @Test("MediaAttachment initialization for image")
    func mediaAttachmentImageInit() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let image = MediaAttachment(
            id: id,
            noteId: noteId,
            type: .image,
            originalFileName: "photo.jpg",
            thumbnailFileName: "photo_thumb.jpg",
            optimizedFileName: "photo_optimized.jpg",
            fileSize: 2_048_000,
            width: 1920,
            height: 1080,
            duration: nil,
            createdAt: createdAt
        )

        #expect(image.id == id)
        #expect(image.noteId == noteId)
        #expect(image.type == .image)
        #expect(image.originalFileName == "photo.jpg")
        #expect(image.thumbnailFileName == "photo_thumb.jpg")
        #expect(image.optimizedFileName == "photo_optimized.jpg")
        #expect(image.fileSize == 2_048_000)
        #expect(image.width == 1920)
        #expect(image.height == 1080)
        #expect(image.duration == nil)
        #expect(image.createdAt == createdAt)
    }

    @Test("MediaAttachment initialization for video")
    func mediaAttachmentVideoInit() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let video = MediaAttachment(
            id: id,
            noteId: noteId,
            type: .video,
            originalFileName: "video.mp4",
            thumbnailFileName: "video_thumb.jpg",
            optimizedFileName: nil,
            fileSize: 10_485_760,
            width: 1920,
            height: 1080,
            duration: 120.5,
            createdAt: createdAt
        )

        #expect(video.id == id)
        #expect(video.noteId == noteId)
        #expect(video.type == .video)
        #expect(video.originalFileName == "video.mp4")
        #expect(video.thumbnailFileName == "video_thumb.jpg")
        #expect(video.optimizedFileName == nil)
        #expect(video.fileSize == 10_485_760)
        #expect(video.width == 1920)
        #expect(video.height == 1080)
        #expect(video.duration == 120.5)
        #expect(video.createdAt == createdAt)
    }

    @Test("MediaAttachment minimal initialization")
    func mediaAttachmentMinimalInit() {
        let noteId = UUID()

        let attachment = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "simple.jpg",
            fileSize: 1024
        )

        #expect(attachment.noteId == noteId)
        #expect(attachment.type == .image)
        #expect(attachment.originalFileName == "simple.jpg")
        #expect(attachment.fileSize == 1024)
        #expect(attachment.thumbnailFileName == nil)
        #expect(attachment.optimizedFileName == nil)
        #expect(attachment.width == nil)
        #expect(attachment.height == nil)
        #expect(attachment.duration == nil)
    }

    @Test("MediaAttachment type variations")
    func mediaAttachmentTypeVariations() {
        let noteId = UUID()

        // Image type
        let image = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 2_048_000
        )
        #expect(image.type == .image)

        // Video type
        let video = MediaAttachment(
            noteId: noteId,
            type: .video,
            originalFileName: "video.mp4",
            fileSize: 10_485_760,
            duration: 60.0
        )
        #expect(video.type == .video)
        #expect(video.duration == 60.0)
    }

    @Test("MediaAttachment file size ranges")
    func mediaAttachmentFileSizeRanges() {
        let testCases: [(Int64, String)] = [
            (0, "empty"),
            (1024, "1KB"),
            (1_048_576, "1MB"),
            (10_485_760, "10MB"),
            (104_857_600, "100MB"),
            (1_073_741_824, "1GB"),
        ]

        for (fileSize, description) in testCases {
            let attachment = MediaAttachment(
                noteId: UUID(),
                type: .image,
                originalFileName: "file_\(description).jpg",
                fileSize: fileSize
            )

            #expect(attachment.fileSize == fileSize)

            // Verify size ranges
            if fileSize == 0 {
                #expect(attachment.fileSize == 0)
            } else if fileSize < 1_048_576 {
                #expect(attachment.fileSize < 1_048_576)
            } else if fileSize < 1_073_741_824 {
                #expect(attachment.fileSize >= 1_048_576 && attachment.fileSize < 1_073_741_824)
            } else {
                #expect(attachment.fileSize >= 1_073_741_824)
            }
        }
    }

    @Test("MediaAttachment image dimensions")
    func mediaAttachmentImageDimensions() {
        struct DimensionTestCase {
            let width: Int
            let height: Int
            let description: String
        }

        let testCases = [
            DimensionTestCase(width: 640, height: 480, description: "VGA"),
            DimensionTestCase(width: 1280, height: 720, description: "HD"),
            DimensionTestCase(width: 1920, height: 1080, description: "Full HD"),
            DimensionTestCase(width: 3840, height: 2160, description: "4K"),
            DimensionTestCase(width: 7680, height: 4320, description: "8K"),
            DimensionTestCase(width: 1080, height: 1920, description: "Portrait Full HD"),
            DimensionTestCase(width: 1080, height: 1080, description: "Square"),
        ]

        for testCase in testCases {
            let attachment = MediaAttachment(
                noteId: UUID(),
                type: .image,
                originalFileName: "\(testCase.description).jpg",
                thumbnailFileName: "\(testCase.description)_thumb.jpg",
                fileSize: Int64(testCase.width * testCase.height * 3), // Rough RGB estimate
                width: testCase.width,
                height: testCase.height
            )

            #expect(attachment.width == testCase.width)
            #expect(attachment.height == testCase.height)

            // Calculate aspect ratio
            let aspectRatio = Double(testCase.width) / Double(testCase.height)

            if testCase.width == testCase.height {
                #expect(aspectRatio == 1.0)
            } else if testCase.width > testCase.height {
                #expect(aspectRatio > 1.0)
            } else {
                #expect(aspectRatio < 1.0)
            }
        }
    }

    @Test("MediaAttachment video duration")
    func mediaAttachmentVideoDuration() {
        let testCases: [(Double, String)] = [
            (0.0, "0 seconds"),
            (10.0, "10 seconds"),
            (60.0, "1 minute"),
            (90.5, "1.5 minutes"),
            (300.0, "5 minutes"),
            (3600.0, "1 hour"),
            (7200.0, "2 hours"),
        ]

        for (duration, description) in testCases {
            let attachment = MediaAttachment(
                noteId: UUID(),
                type: .video,
                originalFileName: "video_\(description.replacingOccurrences(of: " ", with: "_")).mp4",
                thumbnailFileName: "video_thumb.jpg",
                fileSize: Int64(duration * 1_000_000), // Rough estimate
                width: 1920,
                height: 1080,
                duration: duration
            )

            #expect(attachment.duration == duration)

            // Verify duration ranges
            if duration < 60 {
                #expect(attachment.duration! < 60)
            } else if duration < 3600 {
                #expect(attachment.duration! >= 60 && attachment.duration! < 3600)
            } else {
                #expect(attachment.duration! >= 3600)
            }
        }
    }

    @Test("MediaAttachment thumbnail and optimized file handling")
    func mediaAttachmentThumbnailAndOptimizedHandling() {
        // With both thumbnail and optimized
        let fullMedia = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "photo.jpg",
            thumbnailFileName: "photo_thumb.jpg",
            optimizedFileName: "photo_optimized.jpg",
            fileSize: 2_048_000
        )

        #expect(fullMedia.thumbnailFileName == "photo_thumb.jpg")
        #expect(fullMedia.optimizedFileName == "photo_optimized.jpg")

        // With only thumbnail
        let withThumb = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "image.jpg",
            thumbnailFileName: "image_thumb.jpg",
            fileSize: 2_048_000
        )

        #expect(withThumb.thumbnailFileName == "image_thumb.jpg")
        #expect(withThumb.optimizedFileName == nil)

        // Without thumbnail or optimized
        let minimal = MediaAttachment(
            noteId: UUID(),
            type: .video,
            originalFileName: "raw_video.mp4",
            fileSize: 10_485_760
        )

        #expect(minimal.thumbnailFileName == nil)
        #expect(minimal.optimizedFileName == nil)
    }

    @Test("MediaAttachment creation date")
    func mediaAttachmentCreationDate() {
        let now = Date()
        let past = Date().addingTimeInterval(-86400 * 30) // 30 days ago
        let future = Date().addingTimeInterval(86400) // Tomorrow (shouldn't happen but test anyway)

        let dates = [now, past, future]

        for date in dates {
            let attachment = MediaAttachment(
                noteId: UUID(),
                type: .image,
                originalFileName: "file.jpg",
                fileSize: 1024,
                createdAt: date
            )

            #expect(attachment.createdAt == date)
        }
    }

    @Test("MediaAttachment file name variations")
    func mediaAttachmentFileNameVariations() {
        let fileNames = [
            "simple.jpg",
            "file with spaces.pdf",
            "file-with-dashes.mp4",
            "file_with_underscores.png",
            "file.with.multiple.dots.doc",
            "UPPERCASE.JPG",
            "MixedCase.Pdf",
            "unicode_文件名.txt",
            "emoji_😀.jpg",
            "very_long_file_name_that_contains_many_characters_and_might_be_truncated_in_some_systems.extension",
        ]

        for fileName in fileNames {
            let attachment = MediaAttachment(
                noteId: UUID(),
                type: .image,
                originalFileName: fileName,
                fileSize: 1024
            )

            #expect(attachment.originalFileName == fileName)
            #expect(!attachment.originalFileName.isEmpty)
        }
    }

    @Test("MediaAttachment equality")
    func mediaAttachmentEquality() {
        let id1 = UUID()
        let id2 = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let attachment1 = MediaAttachment(
            id: id1,
            noteId: noteId,
            type: .image,
            originalFileName: "file.jpg",
            thumbnailFileName: "thumb.jpg",
            fileSize: 1024,
            width: 100,
            height: 100,
            createdAt: createdAt
        )

        let attachment2 = MediaAttachment(
            id: id1,
            noteId: noteId,
            type: .image,
            originalFileName: "file.jpg",
            thumbnailFileName: "thumb.jpg",
            fileSize: 1024,
            width: 100,
            height: 100,
            createdAt: createdAt
        )

        let attachment3 = MediaAttachment(
            id: id2,
            noteId: noteId,
            type: .image,
            originalFileName: "file.jpg",
            thumbnailFileName: "thumb.jpg",
            fileSize: 1024,
            width: 100,
            height: 100,
            createdAt: createdAt
        )

        // Same ID should be considered equal
        #expect(attachment1.id == attachment2.id)

        // Different ID should not be equal
        #expect(attachment1.id != attachment3.id)
    }

    @Test("MediaAttachment Codable")
    func mediaAttachmentCodable() throws {
        let attachment = MediaAttachment(
            noteId: UUID(),
            type: .video,
            originalFileName: "video.mp4",
            thumbnailFileName: "video_thumb.jpg",
            optimizedFileName: "video_optimized.mp4",
            fileSize: 10_485_760,
            width: 1920,
            height: 1080,
            duration: 120.5,
            textOverlay: "Test overlay text",
            displayOrder: 3,
            processingStatus: .processing
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(attachment)

        let decoder = JSONDecoder()
        let decodedAttachment = try decoder.decode(MediaAttachment.self, from: data)

        #expect(decodedAttachment.id == attachment.id)
        #expect(decodedAttachment.noteId == attachment.noteId)
        #expect(decodedAttachment.type == attachment.type)
        #expect(decodedAttachment.originalFileName == attachment.originalFileName)
        #expect(decodedAttachment.thumbnailFileName == attachment.thumbnailFileName)
        #expect(decodedAttachment.optimizedFileName == attachment.optimizedFileName)
        #expect(decodedAttachment.fileSize == attachment.fileSize)
        #expect(decodedAttachment.width == attachment.width)
        #expect(decodedAttachment.height == attachment.height)
        #expect(decodedAttachment.duration == attachment.duration)
        #expect(decodedAttachment.textOverlay == attachment.textOverlay)
        #expect(decodedAttachment.displayOrder == attachment.displayOrder)
        #expect(decodedAttachment.processingStatus == attachment.processingStatus)
    }

    @Test("MediaAttachment text overlay")
    func mediaAttachmentTextOverlay() {
        let noteId = UUID()

        // Test with text overlay
        let withOverlay = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024,
            textOverlay: "Summer vacation 2024"
        )
        #expect(withOverlay.textOverlay == "Summer vacation 2024")

        // Test without text overlay
        let withoutOverlay = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "photo2.jpg",
            fileSize: 2048
        )
        #expect(withoutOverlay.textOverlay == nil)

        // Test with empty text overlay
        let emptyOverlay = MediaAttachment(
            noteId: noteId,
            type: .video,
            originalFileName: "video.mp4",
            fileSize: 10240,
            textOverlay: ""
        )
        #expect(emptyOverlay.textOverlay == "")
    }

    @Test("MediaAttachment display order")
    func mediaAttachmentDisplayOrder() {
        let noteId = UUID()

        // Default display order should be 0
        let defaultOrder = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024
        )
        #expect(defaultOrder.displayOrder == 0)

        // Custom display order
        let customOrders = [0, 1, 5, 10, 100]
        for order in customOrders {
            let attachment = MediaAttachment(
                noteId: noteId,
                type: .image,
                originalFileName: "photo_\(order).jpg",
                fileSize: 1024,
                displayOrder: order
            )
            #expect(attachment.displayOrder == order)
        }
    }

    @Test("MediaAttachment processing status")
    func mediaAttachmentProcessingStatus() {
        let noteId = UUID()

        // Default status should be completed
        let defaultStatus = MediaAttachment(
            noteId: noteId,
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024
        )
        #expect(defaultStatus.processingStatus == .completed)

        // Test all processing statuses
        let statuses: [MediaProcessingStatus] = [.pending, .processing, .completed, .failed]
        for status in statuses {
            let attachment = MediaAttachment(
                noteId: noteId,
                type: .video,
                originalFileName: "video.mp4",
                fileSize: 10240,
                processingStatus: status
            )
            #expect(attachment.processingStatus == status)
        }
    }

    @Test("MediaProcessingStatus Codable")
    func mediaProcessingStatusCodable() throws {
        let statuses: [MediaProcessingStatus] = [.pending, .processing, .completed, .failed]

        for status in statuses {
            let encoder = JSONEncoder()
            let data = try encoder.encode(status)

            let decoder = JSONDecoder()
            let decodedStatus = try decoder.decode(MediaProcessingStatus.self, from: data)

            #expect(decodedStatus == status)
        }
    }
}
