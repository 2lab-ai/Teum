@testable import TeumApple
import TeumCore
import Foundation

// MARK: - Mock ZipArchiver for Tests

class MockZipArchiver: IZipArchiver {
    var extractedFiles: [String: Data] = [:]
    var shouldFailExtract = false
    var shouldFailCreate = false
    var lastCreatedZipContent: [String: Data] = [:] // Store what was "zipped"
    var useValidAudioFiles = false // Flag to control whether to create valid M4A files

    // Public property to access captured content from tests
    var capturedContent: [String: Data] {
        lastCreatedZipContent
    }

    func extractZipArchive(from _: URL, to destDir: URL) throws {
        if shouldFailExtract {
            throw NSError(
                domain: "MockZipArchiver",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Mock extraction failed"]
            )
        }

        // For test purposes, simulate extraction by creating expected structure
        let fileManager = FileManager.default

        // For round-trip testing, always use the most recently created content if available
        // This handles the case where the ZIP is saved with a different name during import
        let filesToExtract = !lastCreatedZipContent.isEmpty ? lastCreatedZipContent : extractedFiles

        // If no files to extract, return early (this shouldn't happen in normal usage)
        guard !filesToExtract.isEmpty else {
            return
        }

        // Create notes.json from the mock data
        if let notesData = filesToExtract["notes.json"] {
            let notesURL = destDir.appendingPathComponent("notes.json")
            try notesData.write(to: notesURL)
        }

        // Create audio directory and files
        let audioFiles = filesToExtract.filter { $0.key.hasPrefix("audio/") }
        if !audioFiles.isEmpty {
            let audioDir = destDir.appendingPathComponent("audio")
            try fileManager.createDirectory(at: audioDir, withIntermediateDirectories: true)

            for (path, data) in audioFiles {
                let fileName = String(path.dropFirst(6)) // Remove "audio/" prefix
                let audioURL = audioDir.appendingPathComponent(fileName)

                // Only create valid M4A files when specifically needed for import validation
                // This flag is set by tests that need to pass AVFoundation validation
                if useValidAudioFiles, fileName.hasSuffix(".m4a") {
                    try TestAudioHelper.createValidM4AFile(at: audioURL)
                } else {
                    // For normal mock tests, use the original data
                    try data.write(to: audioURL)
                }
            }
        }

        // Create media directory and files
        let mediaFiles = filesToExtract.filter { $0.key.hasPrefix("media/") }
        if !mediaFiles.isEmpty {
            let mediaDir = destDir.appendingPathComponent("media")
            try fileManager.createDirectory(at: mediaDir, withIntermediateDirectories: true)

            for (path, data) in mediaFiles {
                let fileName = String(path.dropFirst(6)) // Remove "media/" prefix
                let mediaURL = mediaDir.appendingPathComponent(fileName)
                try data.write(to: mediaURL)
            }
        }
    }

    func createZipArchive(from sourceDir: URL, to zipURL: URL) throws {
        if shouldFailCreate {
            throw NSError(
                domain: "MockZipArchiver",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Mock creation failed"]
            )
        }

        // For test purposes, read the contents of sourceDir and store them
        // This simulates creating a ZIP by capturing what would be zipped
        lastCreatedZipContent = [:]

        let fileManager = FileManager.default

        // Use a simpler approach - enumerate all items
        if let enumerator = fileManager.enumerator(at: sourceDir, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                // Skip the ZIP files themselves
                if fileURL.lastPathComponent == "export.zip" || fileURL.lastPathComponent == "import.zip" {
                    continue
                }

                // Check if it's a file (not a directory)
                var isDirectory: ObjCBool = false
                guard fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
                      !isDirectory.boolValue
                else {
                    continue
                }

                // Get relative path from sourceDir
                let sourcePath = sourceDir.standardizedFileURL.path
                let filePath = fileURL.standardizedFileURL.path

                guard filePath.hasPrefix(sourcePath) else {
                    continue
                }

                var relativePath = String(filePath.dropFirst(sourcePath.count))
                // Remove leading slash if present
                while relativePath.hasPrefix("/") {
                    relativePath = String(relativePath.dropFirst())
                }

                // Read file content
                if let data = try? Data(contentsOf: fileURL) {
                    lastCreatedZipContent[relativePath] = data
                }
            }
        }

        // Store the content for the next extraction
        // This simulates the round-trip where export creates data that import reads
        extractedFiles = lastCreatedZipContent

        // Create a mock ZIP file (just needs to exist and be non-empty)
        try Data("MockZIP".utf8).write(to: zipURL)
    }
}

// MARK: - Test Helpers

extension MockZipArchiver {
    /// Configure the mock with a simple notes.json file
    func setupWithSimpleNotesJSON(_ notes: [EnhancedExportedNote], schemaVersion: String = "2.0") throws {
        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: notes,
            audioMetadata: nil,
            schemaVersion: schemaVersion
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(exportData)

        extractedFiles = ["notes.json": jsonData]
    }

    /// Configure the mock with notes and audio files
    func setupWithAudioFiles(_ notes: [EnhancedExportedNote], audioFiles: [String: Data] = [:]) throws {
        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: notes,
            audioMetadata: audioFiles.map { fileName, data in
                AudioExportMetadata(
                    id: UUID().uuidString,
                    noteId: notes.first?.id ?? "",
                    fileName: fileName,
                    duration: 10.0,
                    fileSize: Int64(data.count),
                    createdAt: Date(),
                    transcription: nil
                )
            },
            schemaVersion: "2.0"
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(exportData)

        var files: [String: Data] = ["notes.json": jsonData]
        for (fileName, data) in audioFiles {
            files["audio/\(fileName)"] = data
        }
        extractedFiles = files
    }

    /// Configure the mock with notes and media files
    func setupWithMediaFiles(_ notes: [EnhancedExportedNote], mediaFiles: [String: Data] = [:]) throws {
        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: notes,
            audioMetadata: nil,
            mediaMetadata: mediaFiles.map { fileName, data in
                MediaExportMetadata(
                    id: UUID().uuidString,
                    noteId: notes.first?.id ?? "",
                    fileName: fileName,
                    mimeType: "image/jpeg",
                    fileSize: Int64(data.count),
                    createdAt: Date(),
                    type: "image",
                    width: 100,
                    height: 100,
                    duration: nil,
                    thumbnailFileName: nil,
                    optimizedFileName: nil
                )
            },
            schemaVersion: "2.0"
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(exportData)

        var files: [String: Data] = ["notes.json": jsonData]
        for (fileName, data) in mediaFiles {
            files["media/\(fileName)"] = data
        }
        extractedFiles = files
    }
}
