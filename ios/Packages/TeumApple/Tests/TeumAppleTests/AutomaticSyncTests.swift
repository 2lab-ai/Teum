import Foundation
import TeumCore
@testable import TeumApple
import XCTest

/// A private in-memory Git repository. No network, keychain, or real account.
private final class MemoryGit: HTTPClient {
    var files = [String: String]()
    var pending = [String: String]()
    var blobs = [String: Data]()
    var commits = 0
    var cacheHits = 0
    var truncated = false
    var rejectNext = false
    var isPrivate = true
    var head: String { String(format: "%040x", commits + 1) }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try XCTUnwrap(request.url)
        let path = url.path
        let body = try request.httpBody.map { try JSONSerialization.jsonObject(with: $0) as! [String: Any] } ?? [:]
        var status = request.httpMethod == "POST" ? 201 : 200
        let answer: [String: Any]
        if path.hasSuffix("/commits"), url.query == "per_page=1" {
            let etag = "\"\(head)\""
            let cached = request.value(forHTTPHeaderField: "If-None-Match") == etag
            if cached { cacheHits += 1 }
            let bytes = cached ? Data() : try JSONSerialization.data(withJSONObject: [["sha": head]])
            return (bytes, HTTPURLResponse(url: url, statusCode: cached ? 304 : 200,
                                           httpVersion: nil, headerFields: ["ETag": etag])!)
        }
        if path.hasSuffix("/mono-backup-test") {
            answer = ["full_name": "demo/mono-backup-test", "private": isPrivate, "default_branch": "main"]
        } else if path.contains("/git/ref/") {
            answer = ["object": ["sha": head]]
        } else if path.contains("/git/commits/") {
            answer = ["tree": ["sha": head]]
        } else if path.contains("/git/trees/") {
            answer = ["truncated": truncated, "tree": files.map { ["path": $0.key, "sha": $0.value, "type": "blob"] }]
        } else if path.contains("/git/blobs/") {
            let bytes = try XCTUnwrap(blobs[url.lastPathComponent])
            return (bytes, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        } else if path.hasSuffix("/git/blobs") {
            let id = String(format: "%040x", blobs.count + 100)
            blobs[id] = Data(base64Encoded: body["content"] as! String)
            answer = ["sha": id]
        } else if path.hasSuffix("/git/trees") {
            XCTAssertEqual(body["base_tree"] as? String, head)
            pending = files
            for change in body["tree"] as! [[String: Any]] {
                pending[change["path"] as! String] = change["sha"] as? String
            }
            answer = ["sha": head]
        } else if path.hasSuffix("/git/commits") {
            XCTAssertEqual(body["parents"] as? [String], [head])
            answer = ["sha": String(format: "%040x", commits + 2)]
        } else if path.contains("/git/refs/") {
            XCTAssertEqual(body["force"] as? Bool, false)
            if rejectNext { status = 409; rejectNext = false } else { files = pending; commits += 1 }
            answer = [:]
        } else { throw URLError(.unsupportedURL) }
        return (try JSONSerialization.data(withJSONObject: answer),
                HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
private final class MemoryNotes: DayNoteProviding {
    var book = NoteBook()
    var notes: [DayNote] { book.visible }
    func loadNotes() -> [DayNote] { notes }
    func loadAllNotes() -> [DayNote] { notes }
    func loadNote(withId id: UUID) -> DayNote? { book.note(id: id) }
    func restoreSnapshot() throws -> NoteBook { book }
    func replaceAllNotes(with incoming: [DayNote], ifUnchanged snapshot: NoteBook) throws {
        guard book == snapshot else { throw GitHubRevision.Failure.changed }
        book = NoteBook(notes: incoming)
    }
    func audioRecordings(for noteId: UUID) -> [AudioRecording] { [] }
    func addAudioRecording(_ recording: AudioRecording, to noteId: UUID) {}
    func importNote(_ note: DayNote) async throws {}
    func registerAudioRecording(_ recording: AudioRecording, for noteId: UUID) async {}
    func registerMediaAttachment(_ attachment: MediaAttachment, for noteId: UUID) async {}
    func clearCache() async {}
    func updateWidgets() async {}
}

private final class MemoryMedia: MockMediaService, SyncMediaMetadataStore {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
    override func processAndStore(media: MediaAttachment, data: Data) async throws -> MediaAttachment {
        try data.write(to: file, options: .atomic)
        addMediaAttachment(media)
        return media
    }
    override func getMediaURL(for attachment: MediaAttachment, version: MediaVersion) -> URL? { file }
    func addMediaAttachment(_ attachment: MediaAttachment) { mediaAttachments[attachment.id] = attachment }
}

final class AutomaticSyncTests: XCTestCase {
    @MainActor
    func testDirtyTokensSurviveRestartAndInFlightEditsWithoutPersistingNoteText() async throws {
        let suite = "test.queue.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "com.mono.github.sync.queue"
        let note = DayNote(text: "private note")
        let legacyID = UUID()
        let legacy = ["noteId": note.id.uuidString, "id": legacyID.uuidString, "operation": "create",
                      "timestamp": "2025-10-20T10:10:10Z", "payload": Data(note.text.utf8).base64EncodedString()]
        defaults.set(try JSONSerialization.data(withJSONObject: [legacy]), forKey: key)
        let persistence = QueuePersistence(userDefaults: defaults)
        let queue = SyncQueueManager(persistence: persistence)
        XCTAssertEqual(queue.getAllItems().first?.id, legacyID)
        let cleaned = try XCTUnwrap(defaults.data(forKey: key))
        XCTAssertNil(cleaned.range(of: Data("payload".utf8)))
        let observer = NoteSyncCoordinator(observer: SyncQueueObserver(queueManager: queue))
        observer.processSaveNote(note, isNew: false)
        queue.removeItems(withIds: [legacyID])
        let submitted = try XCTUnwrap(queue.getAllItems().first)
        XCTAssertNotEqual(submitted.id, legacyID)
        observer.processSaveNotes([], previousNotes: [note])
        queue.removeItems(withIds: [submitted.id])
        let restarted = SyncQueueManager(persistence: persistence)
        XCTAssertEqual(restarted.queueCount, 1)
        XCTAssertEqual(restarted.getAllItems().first?.operation, .delete)
        restarted.clearQueue()
        XCTAssertNil(defaults.data(forKey: key))
    }

    @MainActor
    func testManualRefreshDuringProbeJoinsOneFullPass() async throws {
        let suite = "test.schedule.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let queue = SyncQueueManager(persistence: QueuePersistence(userDefaults: defaults))
        var calls = [Bool]()
        var manual: Task<Void, Error>?
        var scheduler: QueueBasedSyncScheduler!
        scheduler = QueueBasedSyncScheduler(queue: queue) { automatic in
            calls.append(automatic)
            if calls.count == 1 {
                manual = scheduler.trigger(manual: true)
                scheduler.trigger(manual: true)
                scheduler.trigger(edited: true)
            }
        }
        defer { scheduler.stop(); scheduler = nil }
        scheduler.start(runImmediately: false)
        let automatic = try XCTUnwrap(scheduler.trigger())
        try await automatic.value
        let joined = try XCTUnwrap(manual)
        try await joined.value
        XCTAssertEqual(calls, [true, false])
        XCTAssertEqual(scheduler.getStatistics().processedBatchCount, 2)
    }

    @MainActor
    func testFailureBackoffManualRecoveryAndSessionReplacement() async throws {
        let suite = "test.retry.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let queue = SyncQueueManager(persistence: QueuePersistence(userDefaults: defaults))
        var calls = 0
        let scheduler = QueueBasedSyncScheduler(queue: queue) { _ in
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            if calls == 3 { throw GitHubAPIError.httpError(statusCode: 429) }
        }
        defer { scheduler.stop() }
        scheduler.start(runImmediately: false)
        let offline = try XCTUnwrap(scheduler.trigger())
        do { try await offline.value; XCTFail("Expected offline failure") } catch is URLError {}
        XCTAssertNil(scheduler.trigger())
        XCTAssertFalse(scheduler.getStatistics().isRateLimited)
        let manual = try XCTUnwrap(scheduler.trigger(manual: true))
        try await manual.value
        let limited = try XCTUnwrap(scheduler.trigger())
        do { try await limited.value; XCTFail("Expected throttling") }
        catch GitHubAPIError.httpError(statusCode: 429) {}
        XCTAssertTrue(scheduler.getStatistics().isRateLimited)
        XCTAssertNil(scheduler.trigger(manual: true))
        scheduler.stop()
        scheduler.start(runImmediately: false)
        let stale = try XCTUnwrap(scheduler.trigger())
        scheduler.stop()
        scheduler.start(runImmediately: false)
        let next = try XCTUnwrap(scheduler.trigger())
        do { try await stale.value; XCTFail("A replaced session cannot complete") } catch is CancellationError {}
        try await next.value
        XCTAssertEqual(calls, 4)
        XCTAssertEqual(scheduler.getStatistics().processedBatchCount, 1)
        XCTAssertFalse(scheduler.getStatistics().isRateLimited)
    }

    @MainActor
    func testPairingUnionsBothBooksAndRejectsPartialRemoteDeletion() async throws {
        let suite = "test.pair.\(UUID())"
        let git = MemoryGit()
        let seed = try BackupCodec.generateSeed()
        let a = MemoryNotes(), b = MemoryNotes()
        a.book.save(DayNote(text: "first device"))
        b.book.save(DayNote(text: "offline edit"))
        defer {
            for name in ["a", "b"] { UserDefaults.standard.removePersistentDomain(forName: suite + name) }
        }
        func coordinator(_ device: MemoryNotes) -> GitHubSyncCoordinator {
            GitHubSyncCoordinator(
                notes: device, audio: MockAudioMetadataService(), media: MockMediaService(),
                defaults: UserDefaults(suiteName: suite + (device === a ? "a" : "b"))!,
                api: GitHubAPI(token: "test", client: git)
            )
        }
        let repo = "mono-backup-test"
        let first = coordinator(a), second = coordinator(b)
        func cycle(_ sync: GitHubSyncCoordinator, creating: Bool = false) async throws {
            _ = try await sync.synchronize(owner: "demo", repo: repo, token: "test", seed: seed,
                                           creating: creating, stillConnected: { true })
        }
        try await cycle(first, creating: true)
        let legacy = git.files.removeValue(forKey: "metadata.json")
        git.files["manifest.json"] = legacy
        try await cycle(second)
        try await cycle(first)
        XCTAssertEqual(Set(a.notes.map(\.text)), ["first device", "offline edit"])
        XCTAssertEqual(Set(a.notes.map(\.id)), Set(b.notes.map(\.id)))
        XCTAssertTrue(try second.isLocallyCurrent(owner: "DEMO", repo: repo))
        XCTAssertFalse(try second.isLocallyCurrent(owner: "other", repo: repo))
        b.book.save(DayNote(text: "widget save"))
        XCTAssertFalse(try second.isLocallyCurrent(owner: "demo", repo: repo))
        let before = b.book
        let path = try XCTUnwrap(git.files.keys.first { $0.hasPrefix("notes/") })
        git.files.removeValue(forKey: path)
        do { try await cycle(second); XCTFail("Inconsistent note count must not trash a local note") }
        catch GitHubRevision.Failure.incompleteTree {}
        XCTAssertEqual(b.book, before)
        XCTAssertEqual(git.commits, 2)
    }

    @MainActor
    func testAnnotationOnlyChangesAndClearsRoundTrip() async throws {
        let git = MemoryGit()
        let seed = try BackupCodec.generateSeed()
        let a = MemoryNotes(), b = MemoryNotes()
        let voiceA = MockAudioMetadataService(), voiceB = MockAudioMetadataService()
        let photosA = MemoryMedia(), photosB = MemoryMedia()
        let voice = UUID(), photo = UUID()
        let note = DayNote(text: "same body", audioRecordingIds: [voice], mediaAttachmentIds: [photo])
        a.book.save(note)
        let file = StorageLocation.recordings().appendingPathComponent(voice.uuidString + ".m4a")
        try FileManager.default.createDirectory(at: StorageLocation.recordings(), withIntermediateDirectories: true)
        let suite = "test.annotations.\(UUID())"
        defer {
            for name in ["a", "b"] { UserDefaults.standard.removePersistentDomain(forName: suite + name) }
            for url in [file, photosA.file, photosB.file] { try? FileManager.default.removeItem(at: url) }
            if let name = voiceB.loadRecording(id: voice)?.fileName {
                try? FileManager.default.removeItem(at: StorageLocation.recordings().appendingPathComponent(name))
            }
        }
        try Data([1, 2, 3]).write(to: file)
        try Data([4, 5, 6]).write(to: photosA.file)
        voiceA.saveRecording(AudioRecording(id: voice, noteId: note.id, fileName: file.lastPathComponent,
                                            duration: 1, fileSize: 3))
        photosA.addMediaAttachment(MediaAttachment(id: photo, noteId: note.id, type: .image,
                                                    originalFileName: photosA.file.lastPathComponent, fileSize: 3))
        func cycle(_ device: MemoryNotes, creating: Bool = false) async throws {
            let sync = GitHubSyncCoordinator(
                notes: device, audio: device === a ? voiceA : voiceB, media: device === a ? photosA : photosB,
                defaults: UserDefaults(suiteName: suite + (device === a ? "a" : "b"))!,
                api: GitHubAPI(token: "test", client: git)
            )
            _ = try await sync.synchronize(owner: "demo", repo: "mono-backup-test", token: "test",
                                           seed: seed, creating: creating, stillConnected: { true })
        }
        try await cycle(a, creating: true)
        try await cycle(b)
        var record = try XCTUnwrap(voiceA.loadRecording(id: voice))
        record.transcription = "private transcript"
        voiceA.saveRecording(record)
        try await cycle(a)
        try await cycle(b)
        XCTAssertEqual(voiceB.loadRecording(id: voice)?.transcription, "private transcript")
        try FileManager.default.removeItem(at: photosB.file)
        photosB.mediaAttachments[photo]?.textOverlay = "private caption"
        try await cycle(b)
        try await cycle(a)
        XCTAssertEqual(photosA.mediaAttachments[photo]?.textOverlay, "private caption")
        XCTAssertEqual(try Data(contentsOf: photosB.file), Data([4, 5, 6]))
        XCTAssertEqual(git.commits, 3)
        for bytes in git.blobs.values {
            XCTAssertNil(bytes.range(of: Data("private caption".utf8)))
            XCTAssertNil(bytes.range(of: Data("private transcript".utf8)))
        }
        record.transcription = nil
        voiceA.saveRecording(record)
        photosA.mediaAttachments[photo]?.textOverlay = nil
        try await cycle(a)
        try await cycle(b)
        XCTAssertNil(voiceB.loadRecording(id: voice)?.transcription)
        XCTAssertNil(photosB.mediaAttachments[photo]?.textOverlay)
        XCTAssertEqual(git.commits, 4)
    }

    @MainActor
    func testDisconnectBeforeRefUpdate() async throws {
        let git = MemoryGit()
        let api = GitHubAPI(token: "test", client: git)
        var revision = try await GitHubRevision(api: api, owner: "demo", repo: "mono-backup-test", token: "test")
        try await revision.put("metadata.json", Data("{}".utf8))
        do { _ = try await revision.commit(stillConnected: { false }); XCTFail("Disconnected before publish") }
        catch GitHubRevision.Failure.changed {}
        XCTAssertTrue(git.files.isEmpty)
        XCTAssertEqual(git.commits, 0)
        git.commits += 1
        do { try await revision.verifyHead(); XCTFail("Ref changed before local install") }
        catch GitHubRevision.Failure.changed {}
    }

    @MainActor
    func testTwoDevicesAndRejectedCommit() async throws {
        let git = MemoryGit()
        let seed = try BackupCodec.generateSeed()
        let a = MemoryNotes(), b = MemoryNotes()
        let note = DayNote(text: "original")
        let trash = DayNote(text: "trashed", deletedAt: Date())
        a.book.save(note)
        b.book.save(trash)
        let suite = "test.sync.\(UUID())"
        defer {
            for name in ["a", "b"] { UserDefaults.standard.removePersistentDomain(forName: suite + name) }
        }
        func cycle(_ device: MemoryNotes, creating: Bool = false, words: String? = nil) async throws {
            let sync = GitHubSyncCoordinator(
                notes: device, audio: MockAudioMetadataService(), media: MockMediaService(),
                defaults: UserDefaults(suiteName: suite + (device === a ? "a" : "b"))!,
                api: GitHubAPI(token: "test", client: git)
            )
            _ = try await sync.synchronize(owner: "demo", repo: "mono-backup-test", token: "test",
                                           seed: words ?? seed, creating: creating, stillConnected: { true })
        }

        try await cycle(a, creating: true)
        try await cycle(b)
        XCTAssertEqual(b.notes.map(\.text), ["original"])
        XCTAssertEqual(b.book.trash, [trash])
        func unchangedOnB() async throws -> Bool {
            try await GitHubSyncCoordinator.unchanged(
                api: GitHubAPI(token: "test", client: git), owner: "demo", repo: "mono-backup-test",
                token: "test", defaults: UserDefaults(suiteName: suite + "b")!
            )
        }
        let firstProbe = try await unchangedOnB()
        let repeatProbe = try await unchangedOnB()
        XCTAssertTrue(firstProbe && repeatProbe)
        XCTAssertEqual(git.cacheHits, 1)
        XCTAssertEqual(git.commits, 1)
        a.book.save(DayNote(id: note.id, text: "edited A"))
        b.book.save(DayNote(id: note.id, text: "edited B"))
        try await cycle(a)
        let afterRemoteEdit = try await unchangedOnB()
        XCTAssertFalse(afterRemoteEdit)
        git.rejectNext = true
        do { try await cycle(b); XCTFail("Expected ref race") } catch GitHubAPIError.httpError(statusCode: 409) {}
        try await cycle(b)
        try await cycle(a)
        XCTAssertEqual(Set(a.notes.map(\.text)), ["edited A", "edited B"])
        XCTAssertEqual(Set(a.notes.map(\.id)), Set(b.notes.map(\.id)))
        XCTAssertEqual(git.commits, 3)

        _ = a.book.moveToTrash(id: note.id, at: Date())
        try await cycle(a)
        try await cycle(b)
        XCTAssertEqual(b.notes.map(\.text), ["edited B"])
        XCTAssertEqual(b.book.trash.count, 2)
        let before = b.book
        git.truncated = true
        do { try await cycle(b); XCTFail("Expected truncated tree") } catch GitHubRevision.Failure.incompleteTree {}
        git.truncated = false
        git.isPrivate = false
        do { try await cycle(b); XCTFail("Expected private repo") } catch GitHubRevision.Failure.invalidRepository {}
        git.isPrivate = true
        do { try await cycle(b, words: BackupCodec.generateSeed()); XCTFail("Expected bad key") }
        catch BackupCodec.Error.authenticationFailed {}
        XCTAssertEqual(b.book, before)
        XCTAssertEqual(git.commits, 4)
    }
}
