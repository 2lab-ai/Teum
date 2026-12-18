import Foundation
import TeumApple
import TeumCore

/// Import the production Kotlin writer's ZIP, then send that note back through the Swift exporter.
@main
struct ZipExchange {
    @MainActor
    static func main() async throws {
        precondition(CommandLine.arguments.count == 3)
        precondition(ProcessInfo.processInfo.environment["TEUM_STORAGE_ROOT"]?.isEmpty == false)
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let destination = URL(fileURLWithPath: CommandLine.arguments[2])
        let archiver = ZipArchiver()
        let suite = "zip-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let audio = AudioMetadataService(userDefaults: defaults)
        let importer = NoteImporter(zipArchiver: archiver, audioMetadataService: audio)
        let (result, notes) = try await importer.importNotes(
            from: Data(contentsOf: source), format: .zip, options: ImportOptions(preserveIds: true)
        )
        precondition(result.imported == 1 && notes.count == 1)
        let note = notes[0]
        precondition(note.text == "안녕 Teum" && note.charCount == 7)
        precondition(note.id.uuidString == "ABCDEF00-1234-4321-88AB-001122334455")
        precondition(note.date == ISO8601DateFormatter().date(from: "2026-12-17T06:00:00Z"))
        precondition(note.mediaAttachmentIds?.map(\.uuidString) == ["33445566-0022-4321-88AB-001122334455"])

        let exporter = NoteExporter(zipArchiver: archiver, audioMetadataService: audio)
        let data = try exporter.export(notes: notes, format: .zip, includeStatistics: false)
        try data.write(to: destination, options: .atomic)
        print("PASS Kotlin ZIP → Swift import and export")
    }
}
