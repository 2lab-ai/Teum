import Foundation
@testable import TeumApple
import Testing

@Suite("ZipArchiver Deeply Nested Dirs")
final class ZipArchiverNestedDirectoriesTests {
    let archiver = ZipArchiver()
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ZipArchiverNested_\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test("Archive and extract very deep nesting")
    func deepNested() throws {
        var files: [String: Data] = [:]
        // Create 20-level deep path
        let deepPath = (0 ..< 20).map { "lvl\($0)" }.joined(separator: "/") + "/file.txt"
        files[deepPath] = Data("deep".utf8)
        files["a/b/c/d/e.txt"] = Data("another".utf8)

        let source = tempDir.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for (path, data) in files {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url)
        }

        let archiveURL = tempDir.appendingPathComponent("deep.monoarchive")
        try archiver.createZipArchive(from: source, to: archiveURL)

        let extractDir = tempDir.appendingPathComponent("out")
        try archiver.extractZipArchive(from: archiveURL, to: extractDir)

        #expect(FileManager.default.fileExists(atPath: extractDir.appendingPathComponent(deepPath).path))
        let out = try String(contentsOf: extractDir.appendingPathComponent(deepPath))
        #expect(out == "deep")
    }
}
