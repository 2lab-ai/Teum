@testable import TeumApple
import TeumCore
import XCTest

final class TextTransferTests: XCTestCase {
    @MainActor
    func testTextExportsRoundTripThroughPublicImport() async throws {
        let exporter = NoteExporter(audioMetadataService: MockAudioMetadataService())
        let importer = NoteImporter()
        let date = Date(timeIntervalSince1970: 1_716_930_123)
        let notes = [
            DayNote(date: date, text: "한글, \"escaped\"\n# heading\n\n---\n### 2024-01-01\n"),
            DayNote(date: date.addingTimeInterval(-87), text: "  second\n\nline  "),
        ]
        for (output, input) in [(NoteExporter.ExportFormat.csv, ImportFormat.csv), (.markdown, .markdown)] {
            let data = try exporter.export(notes: notes, format: output)
            let restored = try await importer.importNotes(from: data, format: input)
            XCTAssertEqual(restored.result.imported, 2)
            XCTAssertEqual(restored.notes.map(\.text), notes.map(\.text))
            XCTAssertEqual(restored.notes.map(\.date), notes.map(\.date))
        }
    }

    func testAndroidMarkdownIncludesMillisecondsAndSeparators() throws {
        let content = "# Teum\n\n## Notes\n\n### 2024-01-01T10:00:00.123Z\n\nOne\n\n---\n\n### 2024-01-01T09:00:00.000Z\n\nTwo\n\n---\n\n"
        let result = try NoteImporter().parseMarkdownImport(Data(content.utf8))
        XCTAssertEqual(result.notes.map(\.text), ["One", "Two"])
        XCTAssertEqual(result.notes.first?.date, "2024-01-01T10:00:00.123Z")
    }

    func testCSVHandlesCRLFAndRejectsCorruptRows() throws {
        let importer = NoteImporter()
        let prefix = "\u{feff}Date,Time,Text,Character Count,Audio Count,Media Count\r\n"
        let row = "\"2024-01-01\",\"09:12:58\",\"a\r\nb\",3,0,0\r\n"
        let result = try importer.parseCSVImport(Data((prefix + row).utf8))
        XCTAssertEqual(result.notes.map(\.text), ["a\r\nb"])
        for bad in ["2024-02-31,12:30:45,bad", "2024-01-01,12:00:00,\"oops", "only,two"] {
            XCTAssertThrowsError(try importer.parseCSVImport(Data((prefix + row + bad).utf8)))
        }
        let invalid = "## Notes\n\n### 2024-02-31T10:00:00.000Z\n\nBad\n\n---\n\n"
        XCTAssertThrowsError(try importer.parseMarkdownImport(Data(invalid.utf8)))
    }
}
