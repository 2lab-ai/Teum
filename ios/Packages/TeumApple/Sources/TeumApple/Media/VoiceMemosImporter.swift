// swiftlint:disable file_length
import AVFoundation
import Foundation
import TeumCore
import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
    import UIKit
#endif

@MainActor
public class VoiceMemosImporter: NSObject, ObservableObject {
    public static let shared = VoiceMemosImporter()

    // MARK: - Published Properties

    @Published public var isImporting = false
    @Published public var importProgress: Double = 0.0
    @Published public var lastError: VoiceMemoImportError?

    // MARK: - Private Properties

    private let supportedTypes: [UTType] = [
        .audio,
        .mp3,
        .mpeg4Audio,
        .wav,
        .aiff,
        .appleProtectedMPEG4Audio,
    ]

    private let maxFileSize: Int64 = 100 * 1024 * 1024 // 100MB limit

    // MARK: - Import Methods

    #if canImport(UIKit)
        public func presentDocumentPicker(from viewController: UIViewController) {
            let documentPicker = UIDocumentPickerViewController(
                forOpeningContentTypes: supportedTypes,
                asCopy: true
            )
            documentPicker.delegate = self
            documentPicker.allowsMultipleSelection = true
            documentPicker.shouldShowFileExtensions = true
            viewController.present(documentPicker, animated: true)
        }
    #endif

    public func importAudioFile(at url: URL) async throws -> ImportedAudio {
        isImporting = true
        importProgress = 0.0
        defer {
            isImporting = false
            importProgress = 1.0
        }

        // Validate file
        try await validateAudioFile(at: url)

        // Get audio metadata
        let metadata = try await extractAudioMetadata(from: url)

        // Convert to m4a if needed
        let convertedURL: URL
        if url.pathExtension.lowercased() != "m4a" {
            importProgress = 0.3
            convertedURL = try await convertToM4A(from: url)
        } else {
            convertedURL = url
        }

        importProgress = 0.7

        // Copy to app's audio directory
        let destinationURL = try copyToAudioDirectory(from: convertedURL, originalName: url.lastPathComponent)

        importProgress = 0.9

        // Create imported audio object
        let importedAudio = ImportedAudio(
            fileURL: destinationURL,
            originalName: url.lastPathComponent,
            duration: metadata.duration,
            fileSize: metadata.fileSize,
            importDate: Date()
        )

        importProgress = 1.0

        return importedAudio
    }

    public func importMultipleAudioFiles(_ urls: [URL]) async -> [ImportResult] {
        var results: [ImportResult] = []

        for (index, url) in urls.enumerated() {
            let overallProgress = Double(index) / Double(urls.count)
            await MainActor.run {
                importProgress = overallProgress
            }

            do {
                let importedAudio = try await importAudioFile(at: url)
                results.append(ImportResult(
                    originalURL: url,
                    importedAudio: importedAudio,
                    error: nil
                ))
            } catch {
                results.append(ImportResult(
                    originalURL: url,
                    importedAudio: nil,
                    error: error
                ))
            }
        }

        return results
    }

    // MARK: - Validation

    private func validateAudioFile(at url: URL) async throws {
        // Check if file exists
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VoiceMemoImportError.fileNotFound
        }

        // Check file size
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = attributes[.size] as? Int64 ?? 0

        if fileSize > maxFileSize {
            throw VoiceMemoImportError.fileTooLarge(size: fileSize, maxSize: maxFileSize)
        }

        // Check if it's actually an audio file
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else {
            throw VoiceMemoImportError.notAudioFile
        }
    }

    // MARK: - Metadata Extraction

    private func extractAudioMetadata(from url: URL) async throws -> AudioMetadata {
        let asset = AVURLAsset(url: url)

        // Get duration
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)

        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw VoiceMemoImportError.invalidDuration
        }

        // Get file size
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = attributes[.size] as? Int64 ?? 0

        return AudioMetadata(
            duration: durationSeconds,
            fileSize: fileSize
        )
    }

    // MARK: - Audio Conversion

    // swiftlint:disable:next function_body_length
    private func convertToM4A(from sourceURL: URL) async throws -> URL {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")

        // Create asset
        let asset = AVURLAsset(url: sourceURL)

        // Use newer async export API if available
        #if os(iOS)
            if #available(iOS 18.0, *) {
                // Modern API - directly export the asset
                do {
                    // Create a new asset writer for export
                    let exportSession = AVAssetExportSession(
                        asset: asset,
                        presetName: AVAssetExportPresetAppleM4A
                    )

                    guard let session = exportSession else {
                        throw VoiceMemoImportError.conversionFailed
                    }

                    session.outputURL = outputURL
                    session.outputFileType = .m4a
                    session.shouldOptimizeForNetworkUse = true

                    try await session.export(to: outputURL, as: .m4a)
                    importProgress = 0.7
                    return outputURL
                } catch {
                    if (error as NSError).code == NSUserCancelledError {
                        throw VoiceMemoImportError.cancelled
                    } else {
                        throw VoiceMemoImportError.conversionFailed
                    }
                }
            } else {
                // Legacy API for iOS 17
                guard let exportSession = AVAssetExportSession(
                    asset: asset,
                    presetName: AVAssetExportPresetAppleM4A
                ) else {
                    throw VoiceMemoImportError.conversionFailed
                }

                exportSession.outputURL = outputURL
                exportSession.outputFileType = .m4a
                exportSession.shouldOptimizeForNetworkUse = true

                // Use continuation for older async method
                await withCheckedContinuation { continuation in
                    exportSession.exportAsynchronously {
                        continuation.resume()
                    }
                }

                // Check export status
                switch exportSession.status {
                case .completed: importProgress = 0.7
                    return outputURL
                case .cancelled: throw VoiceMemoImportError.cancelled
                case .failed, .unknown, .exporting, .waiting: throw VoiceMemoImportError.conversionFailed
                @unknown default: throw VoiceMemoImportError.conversionFailed
                }
            }
        #elseif os(macOS)
            if #available(macOS 15.0, *) {
                // Modern API - directly export the asset
                do {
                    // Create a new asset writer for export
                    let exportSession = AVAssetExportSession(
                        asset: asset,
                        presetName: AVAssetExportPresetAppleM4A
                    )

                    guard let session = exportSession else {
                        throw VoiceMemoImportError.conversionFailed
                    }

                    session.outputURL = outputURL
                    session.outputFileType = .m4a
                    session.shouldOptimizeForNetworkUse = true

                    try await session.export(to: outputURL, as: .m4a)
                    importProgress = 0.7
                    return outputURL
                } catch {
                    if (error as NSError).code == NSUserCancelledError {
                        throw VoiceMemoImportError.cancelled
                    } else {
                        throw VoiceMemoImportError.conversionFailed
                    }
                }
            } else {
                // Legacy API for macOS 14 and below
                guard let exportSession = AVAssetExportSession(
                    asset: asset,
                    presetName: AVAssetExportPresetAppleM4A
                ) else {
                    throw VoiceMemoImportError.conversionFailed
                }

                exportSession.outputURL = outputURL
                exportSession.outputFileType = .m4a
                exportSession.shouldOptimizeForNetworkUse = true

                // Use continuation for older async method
                await withCheckedContinuation { continuation in
                    exportSession.exportAsynchronously {
                        continuation.resume()
                    }
                }

                // Check export status
                switch exportSession.status {
                case .completed: importProgress = 0.7
                    return outputURL
                case .cancelled: throw VoiceMemoImportError.cancelled
                case .failed, .unknown, .exporting, .waiting: throw VoiceMemoImportError.conversionFailed
                @unknown default: throw VoiceMemoImportError.conversionFailed
                }
            }
        #endif
    }

    // MARK: - File Management

    private func copyToAudioDirectory(from sourceURL: URL, originalName: String) throws -> URL {
        let audioDirectory = getAudioDirectory()

        // Create unique filename
        let timestamp = Int(Date().timeIntervalSince1970)
        let filename = "imported_\(timestamp)_\(originalName)"
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "", options: .regularExpression)

        let destinationURL = audioDirectory.appendingPathComponent(filename)

        // Ensure extension is .m4a
        let finalURL: URL = if destinationURL.pathExtension.lowercased() != "m4a" {
            destinationURL.deletingPathExtension().appendingPathExtension("m4a")
        } else {
            destinationURL
        }

        // Copy file
        try FileManager.default.copyItem(at: sourceURL, to: finalURL)

        // Clean up temporary file if it's different from source
        if sourceURL.path.contains(NSTemporaryDirectory()) {
            try? FileManager.default.removeItem(at: sourceURL)
        }

        return finalURL
    }

    private func getAudioDirectory() -> URL {
        let audioPath = StorageLocation.recordings()

        // Create directory if it doesn't exist
        if !FileManager.default.fileExists(atPath: audioPath.path) {
            try? FileManager.default.createDirectory(at: audioPath, withIntermediateDirectories: true)
        }

        return audioPath
    }
}

// MARK: - UIDocumentPickerDelegate

#if canImport(UIKit)
    extension VoiceMemosImporter: UIDocumentPickerDelegate {
        public nonisolated func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            Task { @MainActor in
                let results = await importMultipleAudioFiles(urls)

                // Notify about import results
                NotificationCenter.default.post(
                    name: .voiceMemosImported,
                    object: nil,
                    userInfo: ["results": results]
                )
            }
        }

        public nonisolated func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
            Task { @MainActor in
                lastError = .cancelled
            }
        }
    }
#endif

// MARK: - Data Models

public struct ImportedAudio {
    public let fileURL: URL
    public let originalName: String
    public let duration: TimeInterval
    public let fileSize: Int64
    public let importDate: Date

    public init(fileURL: URL, originalName: String, duration: TimeInterval, fileSize: Int64, importDate: Date) {
        self.fileURL = fileURL
        self.originalName = originalName
        self.duration = duration
        self.fileSize = fileSize
        self.importDate = importDate
    }
}

public struct AudioMetadata {
    public let duration: TimeInterval
    public let fileSize: Int64
}

public struct ImportResult {
    public let originalURL: URL
    public let importedAudio: ImportedAudio?
    public let error: Error?

    public var isSuccess: Bool {
        importedAudio != nil && error == nil
    }

    public init(originalURL: URL, importedAudio: ImportedAudio?, error: Error?) {
        self.originalURL = originalURL
        self.importedAudio = importedAudio
        self.error = error
    }
}

// MARK: - Error Types

public enum VoiceMemoImportError: LocalizedError {
    case fileNotFound
    case fileTooLarge(size: Int64, maxSize: Int64)
    case notAudioFile
    case invalidDuration
    case conversionFailed
    case cancelled
    case accessDenied

    public var errorDescription: String? {
        switch self {
        case .fileNotFound: return "The selected file could not be found."
        case let .fileTooLarge(size, maxSize):
            let sizeInMB = Double(size) / (1024 * 1024)
            let maxInMB = Double(maxSize) / (1024 * 1024)
            return String(format: "File too large (%.1fMB). Maximum size is %.0fMB.", sizeInMB, maxInMB)
        case .notAudioFile: return "The selected file is not a valid audio file."
        case .invalidDuration: return "Could not determine audio duration."
        case .conversionFailed: return "Failed to convert audio to compatible format."
        case .cancelled: return "Import was cancelled."
        case .accessDenied: return "Access to the file was denied."
        }
    }
}

// MARK: - Notification Names

public extension Notification.Name {
    static let voiceMemosImported = Notification.Name("voiceMemosImported")
}

// MARK: - SwiftUI Integration

public struct VoiceMemosImportButton: View {
    @StateObject private var importer = VoiceMemosImporter.shared
    @State private var showingError = false

    public var onImport: ((ImportedAudio) -> Void)?

    public init(onImport: ((ImportedAudio) -> Void)?) {
        self.onImport = onImport
    }

    public var body: some View {
        Button(action: importVoiceMemos) {
            Label("Import Audio", systemImage: "square.and.arrow.down")
        }
        .disabled(importer.isImporting)
        .overlay(alignment: .trailing) {
            if importer.isImporting {
                ProgressView(value: importer.importProgress)
                    .progressViewStyle(CircularProgressViewStyle())
                    .scaleEffect(0.8)
                    .padding(.trailing, -20)
            }
        }
        .alert("Import Error", isPresented: $showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            if let error = importer.lastError {
                Text(error.localizedDescription)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .voiceMemosImported)) { notification in
            handleImportResults(notification)
        }
    }

    private func importVoiceMemos() {
        #if !EXTENSION && canImport(UIKit)
            guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else {
                return
            }

            // Find the topmost view controller
            guard let window = windowScene.windows.first(where: { $0.isKeyWindow }) ?? windowScene.windows.first,
                  let rootViewController = window.rootViewController
            else {
                return
            }

            // Get the topmost presented view controller
            var topViewController = rootViewController
            while let presented = topViewController.presentedViewController {
                topViewController = presented
            }

            VoiceMemosImporter.shared.presentDocumentPicker(from: topViewController)
        #endif
    }

    private func handleImportResults(_ notification: Notification) {
        guard let results = notification.userInfo?["results"] as? [ImportResult] else { return }

        for result in results {
            if let importedAudio = result.importedAudio {
                onImport?(importedAudio)
            } else if let error = result.error {
                importer.lastError = error as? VoiceMemoImportError
                showingError = true
                break
            }
        }
    }
}
