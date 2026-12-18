//
//  MediaValidationRulesTests.swift
//  DomainTests
//
//  Comprehensive tests for MediaValidationRules

@testable import TeumCore
import Foundation
import Testing

@Suite("MediaValidationRules Tests")
struct MediaValidationRulesTests {
    // MARK: - File Size Validation Tests

    @Test("Validate image file size")
    func validateImageFileSize() {
        // Valid sizes
        #expect(MediaValidationRules.validateFileSize(1024, for: .image).isValid)
        #expect(MediaValidationRules.validateFileSize(1024 * 1024, for: .image).isValid)
        #expect(MediaValidationRules.validateFileSize(25 * 1024 * 1024, for: .image).isValid)
        #expect(MediaValidationRules.validateFileSize(50 * 1024 * 1024, for: .image).isValid)

        // Invalid sizes
        let oversized = MediaValidationRules.validateFileSize(51 * 1024 * 1024, for: .image)
        #expect(!oversized.isValid)
        #expect(oversized.errorMessage?.contains("50MB") == true)

        let zero = MediaValidationRules.validateFileSize(0, for: .image)
        #expect(!zero.isValid)
        #expect(zero.errorMessage == "Invalid file size")

        let negative = MediaValidationRules.validateFileSize(-100, for: .image)
        #expect(!negative.isValid)
    }

    @Test("Validate video file size")
    func validateVideoFileSize() {
        // Valid sizes
        #expect(MediaValidationRules.validateFileSize(1024, for: .video).isValid)
        #expect(MediaValidationRules.validateFileSize(100 * 1024 * 1024, for: .video).isValid)
        #expect(MediaValidationRules.validateFileSize(500 * 1024 * 1024, for: .video).isValid)

        // Invalid sizes
        let oversized = MediaValidationRules.validateFileSize(501 * 1024 * 1024, for: .video)
        #expect(!oversized.isValid)
        #expect(oversized.errorMessage?.contains("500MB") == true)

        let zero = MediaValidationRules.validateFileSize(0, for: .video)
        #expect(!zero.isValid)
    }

    @Test("File size edge cases")
    func fileSizeEdgeCases() {
        // Exactly at limits
        #expect(MediaValidationRules.validateFileSize(MediaValidationRules.maxImageFileSize, for: .image).isValid)
        #expect(MediaValidationRules.validateFileSize(MediaValidationRules.maxVideoFileSize, for: .video).isValid)

        // One byte over limits
        #expect(!MediaValidationRules.validateFileSize(MediaValidationRules.maxImageFileSize + 1, for: .image).isValid)
        #expect(!MediaValidationRules.validateFileSize(MediaValidationRules.maxVideoFileSize + 1, for: .video).isValid)
    }

    // MARK: - Format Validation Tests

    @Test("Validate image formats")
    func validateImageFormats() {
        // Valid formats
        let validFormats = [
            "photo.jpg",
            "image.jpeg",
            "picture.png",
            "screenshot.heic",
            "PHOTO.JPG",
            "Image.JPEG",
            "Picture.PNG",
            "Screenshot.HEIC",
        ]

        for fileName in validFormats {
            let result = MediaValidationRules.validateFormat(fileName, for: .image)
            #expect(result.isValid, "Expected \(fileName) to be valid")
        }

        // Invalid formats
        let invalidFormats = [
            "document.pdf",
            "video.mp4",
            "audio.mp3",
            "file.gif",
            "archive.zip",
            "noextension",
            "",
            "file.",
            ".jpg",
        ]

        for fileName in invalidFormats {
            let result = MediaValidationRules.validateFormat(fileName, for: .image)
            #expect(!result.isValid, "Expected \(fileName) to be invalid")
            #expect(result.errorMessage?.contains("Unsupported") == true)
        }
    }

    @Test("Validate video formats")
    func validateVideoFormats() {
        // Valid formats
        let validFormats = [
            "video.mp4",
            "movie.mov",
            "clip.m4v",
            "VIDEO.MP4",
            "Movie.MOV",
            "Clip.M4V",
        ]

        for fileName in validFormats {
            let result = MediaValidationRules.validateFormat(fileName, for: .video)
            #expect(result.isValid, "Expected \(fileName) to be valid")
        }

        // Invalid formats
        let invalidFormats = [
            "video.avi",
            "movie.wmv",
            "clip.mkv",
            "audio.mp3",
            "image.jpg",
        ]

        for fileName in invalidFormats {
            let result = MediaValidationRules.validateFormat(fileName, for: .video)
            #expect(!result.isValid, "Expected \(fileName) to be invalid")
        }
    }

    @Test("Format validation with complex filenames")
    func formatValidationComplexFilenames() {
        // Files with multiple dots
        #expect(MediaValidationRules.validateFormat("my.vacation.photo.jpg", for: .image).isValid)
        #expect(MediaValidationRules.validateFormat("clip.2024.12.25.mp4", for: .video).isValid)

        // Files with spaces
        #expect(MediaValidationRules.validateFormat("My Photo.jpg", for: .image).isValid)
        #expect(MediaValidationRules.validateFormat("Family Video.mov", for: .video).isValid)

        // Files with special characters
        #expect(MediaValidationRules.validateFormat("photo-2024_12_25.png", for: .image).isValid)
        #expect(MediaValidationRules.validateFormat("video@home.mp4", for: .video).isValid)
    }

    // MARK: - Dimension Validation Tests

    @Test("Validate image dimensions")
    func testValidateImageDimensions() {
        // Valid dimensions
        let validCases = [
            (100, 100), // Minimum size
            (1920, 1080), // Full HD
            (3840, 2160), // 4K
            (8192, 8192), // Maximum size
            (8192, 100), // Max width, min height
            (100, 8192), // Min width, max height
        ]

        for (width, height) in validCases {
            let result = MediaValidationRules.validateImageDimensions(width: width, height: height)
            #expect(result.isValid, "Expected \(width)x\(height) to be valid")
        }

        // Invalid dimensions - too small
        let tooSmallCases = [
            (99, 100),
            (100, 99),
            (50, 50),
            (0, 0),
            (-100, 100),
        ]

        for (width, height) in tooSmallCases {
            let result = MediaValidationRules.validateImageDimensions(width: width, height: height)
            #expect(!result.isValid)
            #expect(result.errorMessage?.contains("too small") == true)
        }

        // Invalid dimensions - too large
        let tooLargeCases = [
            (8193, 8192),
            (8192, 8193),
            (10000, 10000),
            (Int.max, Int.max),
        ]

        for (width, height) in tooLargeCases {
            let result = MediaValidationRules.validateImageDimensions(width: width, height: height)
            #expect(!result.isValid)
            #expect(result.errorMessage?.contains("too large") == true)
        }
    }

    // MARK: - Video Duration Validation Tests

    @Test("Validate video duration")
    func testValidateVideoDuration() {
        // Valid durations
        let validDurations: [TimeInterval] = [
            0.1, // Very short
            1.0, // 1 second
            60.0, // 1 minute
            180.0, // 3 minutes
            300.0, // 5 minutes (max)
        ]

        for duration in validDurations {
            let result = MediaValidationRules.validateVideoDuration(duration)
            #expect(result.isValid, "Expected \(duration)s to be valid")
        }

        // Invalid durations
        let invalidDurations: [TimeInterval] = [
            0.0, // Zero
            -1.0, // Negative
            301.0, // Over 5 minutes
            600.0, // 10 minutes
            3600.0, // 1 hour
        ]

        for duration in invalidDurations {
            let result = MediaValidationRules.validateVideoDuration(duration)
            #expect(!result.isValid, "Expected \(duration)s to be invalid")
        }
    }

    @Test("Video duration edge cases")
    func videoDurationEdgeCases() {
        // Exactly at limit
        #expect(MediaValidationRules.validateVideoDuration(MediaValidationRules.maxVideoDuration).isValid)

        // Just over limit
        #expect(!MediaValidationRules.validateVideoDuration(MediaValidationRules.maxVideoDuration + 0.1).isValid)

        // Very small positive value
        #expect(MediaValidationRules.validateVideoDuration(0.001).isValid)
    }

    // MARK: - Text Overlay Validation Tests

    @Test("Validate text overlay")
    func testValidateTextOverlay() {
        // Valid text overlays
        #expect(MediaValidationRules.validateTextOverlay(nil).isValid)
        #expect(MediaValidationRules.validateTextOverlay("").isValid)
        #expect(MediaValidationRules.validateTextOverlay("Short text").isValid)
        #expect(MediaValidationRules.validateTextOverlay(String(repeating: "a", count: 200)).isValid)

        // Invalid text overlays
        let tooLong = String(repeating: "a", count: 201)
        let result = MediaValidationRules.validateTextOverlay(tooLong)
        #expect(!result.isValid)
        #expect(result.errorMessage?.contains("200") == true)

        // Edge case: exactly at limit
        let exactLimit = String(repeating: "a", count: MediaValidationRules.maxTextOverlayLength)
        #expect(MediaValidationRules.validateTextOverlay(exactLimit).isValid)
    }

    @Test("Text overlay with special characters")
    func textOverlaySpecialCharacters() {
        let specialTexts = [
            "Hello 👋 World 🌍",
            "Line1\nLine2\nLine3",
            "Special chars: @#$%^&*()",
            "Unicode: 你好世界",
            "Mixed: Hello世界123🎉",
        ]

        for text in specialTexts {
            let result = MediaValidationRules.validateTextOverlay(text)
            #expect(result.isValid, "Expected '\(text)' to be valid")
        }
    }

    // MARK: - Media Data Validation Tests

    @Test("Validate media data")
    func validateMediaData() {
        // Valid image data
        let smallImageData = Data(repeating: 0, count: 1024) // 1KB
        let result1 = MediaValidationRules.validateMedia(
            data: smallImageData,
            type: .image,
            existingMediaCount: 0
        )
        #expect(result1.isValid)

        // Valid video data
        let videoData = Data(repeating: 0, count: 100 * 1024 * 1024) // 100MB
        let result2 = MediaValidationRules.validateMedia(
            data: videoData,
            type: .video,
            existingMediaCount: 5
        )
        #expect(result2.isValid)

        // Too many existing media
        let result3 = MediaValidationRules.validateMedia(
            data: smallImageData,
            type: .image,
            existingMediaCount: MediaValidationRules.maxMediaPerNote
        )
        #expect(!result3.isValid)
        #expect(result3.errorMessage?.contains("Maximum media limit") == true)

        // Oversized image
        let oversizedImageData = Data(repeating: 0, count: 51 * 1024 * 1024) // 51MB
        let result4 = MediaValidationRules.validateMedia(
            data: oversizedImageData,
            type: .image,
            existingMediaCount: 0
        )
        #expect(!result4.isValid)
        #expect(result4.errorMessage?.contains("50MB") == true)
    }

    // MARK: - Complete MediaAttachment Validation Tests

    @Test("Validate complete MediaAttachment")
    func testValidateMediaAttachment() {
        // Valid attachment
        let validAttachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 2 * 1024 * 1024, // 2MB
            width: 1920,
            height: 1080,
            textOverlay: "Valid overlay",
            displayOrder: 0,
            processingStatus: .completed
        )
        #expect(MediaValidationRules.validateMediaAttachment(validAttachment).isValid)

        // Invalid file size
        let oversizedAttachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "huge.jpg",
            fileSize: 100 * 1024 * 1024, // 100MB
            width: 1920,
            height: 1080
        )
        let result1 = MediaValidationRules.validateMediaAttachment(oversizedAttachment)
        #expect(!result1.isValid)
        #expect(result1.errorMessage?.contains("50MB") == true)

        // Invalid format
        let invalidFormatAttachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "document.pdf",
            fileSize: 1024
        )
        let result2 = MediaValidationRules.validateMediaAttachment(invalidFormatAttachment)
        #expect(!result2.isValid)
        #expect(result2.errorMessage?.contains("Unsupported") == true)

        // Invalid dimensions
        let tinyAttachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "tiny.jpg",
            fileSize: 1024,
            width: 50,
            height: 50
        )
        let result3 = MediaValidationRules.validateMediaAttachment(tinyAttachment)
        #expect(!result3.isValid)
        #expect(result3.errorMessage?.contains("too small") == true)

        // Invalid video duration
        let longVideoAttachment = MediaAttachment(
            noteId: UUID(),
            type: .video,
            originalFileName: "long.mp4",
            fileSize: 100 * 1024 * 1024,
            duration: 600 // 10 minutes
        )
        let result4 = MediaValidationRules.validateMediaAttachment(longVideoAttachment)
        #expect(!result4.isValid)
        #expect(result4.errorMessage?.contains("300s") == true)

        // Invalid text overlay
        let longTextAttachment = MediaAttachment(
            noteId: UUID(),
            type: .image,
            originalFileName: "photo.jpg",
            fileSize: 1024,
            textOverlay: String(repeating: "a", count: 250)
        )
        let result5 = MediaValidationRules.validateMediaAttachment(longTextAttachment)
        #expect(!result5.isValid)
        #expect(result5.errorMessage?.contains("200") == true)
    }

    @Test("MediaValidationResult properties")
    func mediaValidationResultProperties() {
        // Success case
        let success = MediaValidationResult.success
        #expect(success.isValid)
        #expect(success.errorMessage == nil)

        // Failure case
        let errorMsg = "Test error message"
        let failure = MediaValidationResult.failure(errorMsg)
        #expect(!failure.isValid)
        #expect(failure.errorMessage == errorMsg)
    }

    @Test("Media count limits")
    func mediaCountLimits() {
        #expect(MediaValidationRules.maxMediaPerNote == 10)
        #expect(MediaValidationRules.maxTotalMediaPerNote == 10)
        #expect(MediaValidationRules.maxMediaPerNote == MediaValidationRules.maxTotalMediaPerNote)
    }
}
