import TeumApple
import TeumCore
import Foundation
@testable import Mono
import Testing

// Simple mock for tests
class TestAudioMetadataService: IAudioMetadataService {
    var audioRecordingsDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("AudioRecordings")
    }

    func loadRecordings(ids _: [UUID]) -> [AudioRecording] { [] }
    func loadRecording(id _: UUID) -> AudioRecording? { nil }
    func saveRecording(_: AudioRecording) {}
    func deleteRecording(_: UUID) -> Bool { false }
    func loadAllRecordings() -> [AudioRecording] { [] }
}

struct NoteExporterTests {
    private func createTestNotes() -> [DayNote] {
        let calendar = Calendar.current
        var notes: [DayNote] = []

        // Create notes for the past 3 days
        for dayOffset in 0 ..< 3 {
            if let date = calendar.date(byAdding: .day, value: -dayOffset, to: Date()) {
                notes.append(DayNote(
                    date: date,
                    text: "Test note \(dayOffset + 1) with some content"
                ))
            }
        }

        return notes
    }

    @Test("Export to Markdown format")
    func markdownExport() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let notes = createTestNotes()

        let data = try exporter.export(notes: notes, format: .markdown, includeStatistics: true)
        let markdown = String(data: data, encoding: .utf8)!

        #expect(markdown.hasPrefix("# Teum\n"))
        #expect(markdown.contains("Test note 1"))
        #expect(markdown.contains("Test note 2"))
        #expect(markdown.contains("Test note 3"))
        #expect(markdown.contains("## Statistics"))
        #expect(markdown.contains("**Total Notes:** 3"))
    }

    @Test("Export to CSV format")
    func cSVExport() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let notes = createTestNotes()

        let data = try exporter.export(notes: notes, format: .csv, includeStatistics: false)
        let csv = String(data: data, encoding: .utf8)!

        #expect(csv.hasPrefix("Date,Time,Text,Character Count,Audio Count,Media Count\n"))
        #expect(csv.contains("Test note 1"))
        #expect(csv.contains("Test note 2"))
        #expect(csv.contains("Test note 3"))

        // Check CSV formatting
        let lines = csv.components(separatedBy: "\n")
        #expect(lines.count >= 4) // Header + 3 notes
    }

    @Test("Export to JSON format")
    func jSONExport() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let notes = createTestNotes()

        let data = try exporter.export(notes: notes, format: .json, includeStatistics: true)

        // Verify it's valid JSON
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(json != nil)

        // Check structure
        let exportedNotes = json?["notes"] as? [[String: Any]]
        #expect(exportedNotes?.count == 3)

        let statistics = json?["statistics"] as? [String: Any]
        #expect(statistics != nil)
        #expect(statistics?["totalNotes"] as? Int == 3)
    }

    @Test("Export empty notes array")
    func emptyNotesExport() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let notes: [DayNote] = []

        let data = try exporter.export(notes: notes, format: .markdown, includeStatistics: false)
        let markdown = String(data: data, encoding: .utf8)!

        #expect(markdown.hasSuffix("## Notes\n\n"))
    }

    @Test("Export handles special characters")
    func specialCharactersExport() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let notes = [
            DayNote(text: "Note with \"quotes\""),
            DayNote(text: "Note with\nnewlines"),
            DayNote(text: "Note with émojis 🎉"),
        ]

        // Test CSV escaping
        let csvData = try exporter.export(notes: notes, format: .csv, includeStatistics: false)
        let csv = String(data: csvData, encoding: .utf8)!

        #expect(csv.contains("\"Note with \"\"quotes\"\"\""))
        #expect(csv.contains("\"Note with\nnewlines\"")) // Newlines kept inside the quotes
        #expect(csv.contains("émojis 🎉"))

        // Test JSON encoding
        let jsonData = try exporter.export(notes: notes, format: .json, includeStatistics: false)
        let json = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        let exportedNotes = json?["notes"] as? [[String: Any]]

        #expect(exportedNotes?[0]["text"] as? String == "Note with \"quotes\"")
        #expect(exportedNotes?[1]["text"] as? String == "Note with\nnewlines")
        #expect(exportedNotes?[2]["text"] as? String == "Note with émojis 🎉")
    }

    @Test("Generate filename includes date")
    func filenameGeneration() {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())

        let formats: [NoteExporter.ExportFormat] = [.markdown, .csv, .json, .pdf]

        for format in formats {
            let filename = exporter.generateFilename(format: format)

            #expect(filename.hasPrefix("MonoExport_"))
            #expect(filename.hasSuffix(".\(format.fileExtension)"))

            // Check date format (yyyy-MM-dd-HHmmss)
            let datePattern = #/MonoExport_(\d{4}-\d{2}-\d{2}-\d{6})\./#
            #expect(filename.contains(datePattern))
        }
    }

    @Test("Statistics calculation in export")
    func exportStatistics() throws {
        let exporter = NoteExporter(audioMetadataService: TestAudioMetadataService())
        let calendar = Calendar.current
        var notes: [DayNote] = []

        // Create a streak of 5 days
        for dayOffset in 0 ..< 5 {
            if let date = calendar.date(byAdding: .day, value: -dayOffset, to: Date()) {
                notes.append(DayNote(
                    date: date,
                    text: String(repeating: "a", count: 20)
                ))
            }
        }

        let data = try exporter.export(notes: notes, format: .json, includeStatistics: true)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let stats = json?["statistics"] as? [String: Any]

        #expect(stats?["totalNotes"] as? Int == 5)
        #expect(stats?["totalCharacters"] as? Int == 100)
        #expect(stats?["averageLength"] as? Int == 20)
        #expect(stats?["longestStreak"] as? Int == 5)
    }

    @Test("Export formats have correct MIME types")
    func mimeTypes() {
        #expect(NoteExporter.ExportFormat.markdown.mimeType == "text/markdown")
        #expect(NoteExporter.ExportFormat.csv.mimeType == "text/csv")
        #expect(NoteExporter.ExportFormat.json.mimeType == "application/json")
        #expect(NoteExporter.ExportFormat.pdf.mimeType == "application/pdf")
    }
}
