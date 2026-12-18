@testable import TeumCore
@testable import TeumApple
import XCTest

final class AudioMetadataServiceTests: XCTestCase {
    /// FileManager subclass to redirect containerURL to a temp directory
    final class TempFileManager: FileManager {
        let base: URL
        init(base: URL) { self.base = base; super.init() }
        override func containerURL(forSecurityApplicationGroupIdentifier groupIdentifier: String) -> URL? {
            let sanitizedID = groupIdentifier.replacingOccurrences(of: ".", with: "_")
            return base.appendingPathComponent(sanitizedID, isDirectory: true)
        }
    }

    func makeService() -> (AudioMetadataService, URL) {
        let suite = UUID().uuidString
        let userDefaults = UserDefaults(suiteName: suite)!
        userDefaults.removePersistentDomain(forName: suite)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let fileManager = TempFileManager(base: temp)
        let service = AudioMetadataService(userDefaults: userDefaults, fileManager: fileManager)
        return (service, temp)
    }

    func testSaveLoadAndDeleteRecording() throws {
        let (svc, tmp) = makeService()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let noteId = UUID()
        let rec = AudioRecording(noteId: noteId, fileName: "test.m4a", duration: 1.2, fileSize: 10)

        svc.saveRecording(rec)
        let all = svc.loadAllRecordings()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.id, rec.id)

        // file URL resolves under temp
        let fileURL = svc.fileURL(for: rec)
        XCTAssertNotNil(fileURL)

        // Delete (no file created, but metadata should be removed)
        XCTAssertTrue(svc.deleteRecording(rec.id))
        XCTAssertEqual(svc.loadAllRecordings().count, 0)
    }

    func testLoadByIdsAndFileChecks() throws {
        let (svc, tmp) = makeService()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let noteId = UUID()
        var rec = AudioRecording(noteId: noteId, fileName: "exists.m4a", duration: 2.0, fileSize: 20)
        svc.saveRecording(rec)

        // Create a fake file to test existence/size
        if let url = svc.fileURL(for: rec) {
            let directory = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data([0, 1, 2, 3]).write(to: url)
            XCTAssertTrue(svc.fileExists(for: rec))
            XCTAssertEqual(svc.fileSize(for: rec), 4)
        }

        // Load by ids
        let loaded = svc.loadRecordings(ids: [rec.id])
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, rec.id)
    }
}
