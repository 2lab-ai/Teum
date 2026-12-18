@testable import TeumApple
import TeumCore
import XCTest

final class NoteExporterTests: XCTestCase {
    func testExportMarkdownAndJSON() throws {
        let exporter = NoteExporter(
            logger: nil,
            zipArchiver: nil,
            audioMetadataService: MockAudioMetadataService(),
            mediaManager: nil
        )
        let notes = [
            DayNote(date: ISO8601DateFormatter().date(from: "2024-01-01T10:00:00Z")!, text: "Hello World"),
        ]

        let markdown = try exporter.export(notes: notes, format: .markdown)
        let mdString = String(data: markdown, encoding: .utf8)!
        XCTAssertTrue(mdString.contains("Hello World"))
        XCTAssertTrue(mdString.lowercased().contains("characters"))

        // JSON export now emits the single canonical EnhancedExportData schema,
        // not the legacy v1.0 ExportData shape (field "content" → "text").
        let jsonData = try exporter.export(notes: notes, format: .json)
        let jsonString = String(data: jsonData, encoding: .utf8)!
        XCTAssertTrue(jsonString.contains("\"text\" : \"Hello World\""))
        XCTAssertTrue(jsonString.contains("\"schemaVersion\" : \"2.0\""))
    }
}
