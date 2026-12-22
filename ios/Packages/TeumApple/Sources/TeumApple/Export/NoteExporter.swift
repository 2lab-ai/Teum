import CoreData
import TeumCore
import Foundation
#if canImport(UIKit)
    import UIKit
#endif
import UniformTypeIdentifiers

/// Handles exporting DayNotes in various formats
public class NoteExporter {
    let logger: ILogger
    let zipArchiver: IZipArchiver?
    let audioMetadataService: IAudioMetadataService
    let mediaManager: IMediaManager?

    public init(
        logger: ILogger? = nil,
        zipArchiver: IZipArchiver? = nil,
        audioMetadataService: IAudioMetadataService,
        mediaManager: IMediaManager? = nil
    ) {
        self.logger = logger ?? ConsoleLogger()
        self.zipArchiver = zipArchiver
        self.audioMetadataService = audioMetadataService
        self.mediaManager = mediaManager
    }

    public enum ExportFormat: String, CaseIterable {
        case markdown = "Markdown"
        case csv = "CSV"
        case json = "JSON"
        case pdf = "PDF"
        case zip = "ZIP Archive"

        public var fileExtension: String {
            switch self {
            case .markdown: "md"
            case .csv: "csv"
            case .json: "json"
            case .pdf: "pdf"
            case .zip: "zip"
            }
        }

        public var mimeType: String {
            switch self {
            case .markdown: "text/markdown"
            case .csv: "text/csv"
            case .json: "application/json"
            case .pdf: "application/pdf"
            case .zip: "application/zip"
            }
        }
    }

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private let isoDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// Export notes in the specified format
    public func export(
        notes: [DayNote],
        format: ExportFormat,
        includeStatistics: Bool = true
    ) throws -> Data {
        let sortedNotes = notes.sorted { $0.date < $1.date }

        switch format {
        case .markdown: return try exportToMarkdown(notes: sortedNotes, includeStatistics: includeStatistics)
        case .csv: return try exportToCSV(notes: sortedNotes)
        case .json: return try exportEnhanced(notes: sortedNotes, includeStatistics: includeStatistics)
        case .pdf: return try exportToPDF(notes: sortedNotes, includeStatistics: includeStatistics)
        case .zip: return try exportToZip(notes: sortedNotes, includeStatistics: includeStatistics)
        }
    }

    // MARK: - Enhanced Export with Versioning

    /// Export notes with enhanced metadata and versioning
    public func exportEnhanced(
        notes: [DayNote],
        includeAudioMetadata: Bool = true,
        includeMediaMetadata: Bool = true,
        includeStatistics: Bool = true
    ) throws -> Data {
        let enhancedData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Mono",
            notes: notes.map { note in
                return EnhancedExportedNote(
                    id: note.id.uuidString,
                    date: isoDateFormatter.string(from: note.date),
                    text: note.text,
                    charCount: note.charCount,
                    audioRecordingIds: note.audioRecordingIds?.map(\.uuidString),
                    transcriptionStatus: note.transcriptionStatus?.rawValue,
                    mediaAttachmentIds: note.mediaAttachmentIds?.map(\.uuidString),
                    deletedAt: note.deletedAt.map { isoDateFormatter.string(from: $0) },
                    createdAt: nil,
                    lastModified: nil,
                    tags: nil,
                    links: nil,
                    location: nil
                )
            },
            audioMetadata: includeAudioMetadata ? extractAudioMetadata(from: notes) : nil,
            mediaMetadata: includeMediaMetadata ? extractMediaMetadata(from: notes) : nil,
            statistics: includeStatistics ? convertToMonoDomainStatistics(calculateStatistics(notes: notes)) : nil,
            schemaVersion: ExportFormatVersion.current
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        return try encoder.encode(enhancedData)
    }

    // MARK: - Statistics

    /// Convert local ExportStatistics to TeumCore.ExportStatistics
    private func convertToMonoDomainStatistics(_ stats: ExportStatistics) -> TeumCore.ExportStatistics {
        // Find the most productive weekday from notesPerDay
        let weekdayFormatter = DateFormatter()
        weekdayFormatter.dateFormat = "EEEE"

        var weekdayCounts: [String: Int] = [:]
        for (dateString, count) in stats.notesPerDay {
            if let date = dateFormatter.date(from: dateString) {
                let weekday = weekdayFormatter.string(from: date)
                weekdayCounts[weekday, default: 0] += count
            }
        }

        let mostProductiveWeekday = weekdayCounts.max { $0.value < $1.value }?.key ?? "Unknown"

        // Get first and last note dates from the notesPerDay keys
        let sortedDates = stats.notesPerDay.keys.compactMap { dateFormatter.date(from: $0) }.sorted()

        return TeumCore.ExportStatistics(
            totalNotes: stats.totalNotes,
            totalCharacters: stats.totalCharacters,
            averageLength: stats.averageCharactersPerNote,
            longestStreak: stats.longestStreak,
            mostProductiveWeekday: mostProductiveWeekday,
            firstNoteDate: sortedDates.first,
            lastNoteDate: sortedDates.last
        )
    }

    func calculateStatistics(notes: [DayNote]) -> ExportStatistics {
        guard !notes.isEmpty else {
            return ExportStatistics(
                totalNotes: 0,
                totalCharacters: 0,
                averageCharactersPerNote: 0,
                notesPerDay: [:],
                mostActiveDay: nil,
                longestStreak: 0,
                currentStreak: 0
            )
        }

        let totalChars = notes.reduce(0) { $0 + $1.charCount }
        let averageChars = totalChars / notes.count

        // Calculate notes per day
        var notesPerDay: [String: Int] = [:]
        for note in notes {
            let dayKey = dateFormatter.string(from: note.date)
            notesPerDay[dayKey, default: 0] += 1
        }

        // Find most active day
        let mostActiveDay = notesPerDay.max { $0.value < $1.value }?.key

        // Streaks: the same calculation as the app and widget (TeumCore Streak)
        let streak = Streak(notes: notes, today: Date(), grid: .onThisDevice)
        let longestStreak = streak.longestStreak
        let currentStreak = streak.currentStreak

        return ExportStatistics(
            totalNotes: notes.count,
            totalCharacters: totalChars,
            averageCharactersPerNote: averageChars,
            notesPerDay: notesPerDay,
            mostActiveDay: mostActiveDay,
            longestStreak: longestStreak,
            currentStreak: currentStreak
        )
    }

    func generateStatisticsMarkdown(notes: [DayNote]) -> String {
        let stats = calculateStatistics(notes: notes)

        var markdown = "## Statistics\n\n"
        markdown += "- **Total Notes:** \(stats.totalNotes)\n"
        markdown += "- **Total Characters:** \(stats.totalCharacters)\n"
        markdown += "- **Average Characters per Note:** \(stats.averageCharactersPerNote)\n"

        if let mostActive = stats.mostActiveDay {
            markdown += "- **Most Active Day:** \(mostActive)\n"
        }

        markdown += "- **Longest Streak:** \(stats.longestStreak) days\n"
        markdown += "- **Current Streak:** \(stats.currentStreak) days\n"

        return markdown
    }

    func generateStatisticsText(notes: [DayNote]) -> String {
        let stats = calculateStatistics(notes: notes)

        var text = "Statistics\n\n"
        text += "Total Notes: \(stats.totalNotes)\n"
        text += "Total Characters: \(stats.totalCharacters)\n"
        text += "Average Characters per Note: \(stats.averageCharactersPerNote)\n"

        if let mostActive = stats.mostActiveDay {
            text += "Most Active Day: \(mostActive)\n"
        }

        text += "Longest Streak: \(stats.longestStreak) days\n"
        text += "Current Streak: \(stats.currentStreak) days\n"

        return text
    }

    // MARK: - Filename Generation

    public func generateFilename(format: ExportFormat) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        return "MonoExport_\(timestamp).\(format.fileExtension)"
    }

    public func generateEnhancedFilename() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        return "MonoExport_Enhanced_\(timestamp).json"
    }
}

// MARK: - Error Types

public enum ExportError: LocalizedError {
    case encodingFailed
    case dataConversionFailed
    case fileSystemError(String)
    case unsupportedFormat
    case zipCreationFailed

    public var errorDescription: String? {
        switch self {
        case .encodingFailed: "Failed to encode data"
        case .dataConversionFailed: "Failed to convert data"
        case let .fileSystemError(message):
            "File system error: \(message)"
        case .unsupportedFormat: "Unsupported export format"
        case .zipCreationFailed: LanguageService.shared.localizedString(for: "Failed to create ZIP archive")
        }
    }
}

// MARK: - Export Data Models

// Legacy v1.0 `ExportData`/`ExportedNote` removed (single-format policy): export emits only the
// canonical `EnhancedExportData` (schemaVersion 2.0); import reads only that schema.

// Note: The ExportStatistics struct here is different from the one in MonoDomain
// This one has additional fields like notesPerDay and currentStreak
public struct ExportStatistics: Codable {
    public let totalNotes: Int
    public let totalCharacters: Int
    public let averageCharactersPerNote: Int
    public let notesPerDay: [String: Int]
    public let mostActiveDay: String?
    public let longestStreak: Int
    public let currentStreak: Int
}

// MARK: - Helper Extensions

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
