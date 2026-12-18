#if !EXTENSION
import Foundation
import TeumCore

protocol SyncMediaMetadataStore {
    func addMediaAttachment(_ attachment: MediaAttachment)
}

#if canImport(UIKit)
extension MediaManager: SyncMediaMetadataStore {}
#endif

/// Fetch missing originals before installing the notes that reference them.
/// Local filenames are generated here, never taken from an untrusted archive.
@MainActor
struct SyncAttachments {
    private typealias Failure = GitHubRevision.Failure
    let audio: IAudioMetadataService
    let media: IMediaService
    let codec: BackupCodec

    /// Only authenticated, explicitly supplied metadata on incoming notes may
    /// change an existing attachment. A missing legacy entry is left intact.
    func applyAnnotations(to notes: [DayNote], transcripts: [UUID: String], overlays: [UUID: String]) throws {
        for note in notes {
            for var record in audio.loadRecordings(ids: note.audioRecordingIds ?? []) {
                guard let value = transcripts[record.id], value != (record.transcription ?? "") else { continue }
                guard record.noteId == note.id else { throw Failure.invalidAttachment }
                record.transcription = value.isEmpty ? nil : value
                audio.saveRecording(record)
                guard audio.loadRecordings(ids: [record.id]).first?.transcription == record.transcription
                else { throw Failure.invalidAttachment }
            }
            for id in note.mediaAttachmentIds ?? [] {
                guard var item = media.mediaAttachments[id], let value = overlays[id],
                      value != (item.textOverlay ?? "") else { continue }
                guard item.noteId == note.id, let store = media as? SyncMediaMetadataStore
                else { throw Failure.invalidAttachment }
                item.textOverlay = value.isEmpty ? nil : value
                store.addMediaAttachment(item)
                guard media.mediaAttachments[id]?.textOverlay == item.textOverlay else { throw Failure.invalidAttachment }
            }
        }
    }

    /// Conflict versions need distinct attachment IDs in the iOS metadata stores.
    func copyFiles(in notes: [DayNote], copies: [UUID: UUID],
                   checkConnection: () throws -> Void) async throws -> [DayNote] {
        guard !copies.isEmpty else { return notes }
        var result = notes
        for i in notes.indices where copies[notes[i].id] != nil {
            try checkConnection()
            let note = notes[i]
            if let ids = note.audioRecordingIds {
                result[i].audioRecordingIds = try ids.map { id in
                    guard let prior = audio.loadRecordings(ids: [id]).first,
                          prior.noteId == copies[note.id] else { throw Failure.invalidAttachment }
                    let uid = UUID()
                    let name = "recording_\(uid).\(try fileExtension(prior.fileName))"
                    let folder = StorageLocation.recordings()
                    try FileManager.default.copyItem(at: folder.appendingPathComponent(prior.fileName),
                                                     to: folder.appendingPathComponent(name))
                    audio.saveRecording(AudioRecording(
                        id: uid, noteId: note.id, fileName: name, duration: prior.duration, fileSize: prior.fileSize,
                        createdAt: prior.createdAt, transcription: prior.transcription,
                        transcriptionLanguage: prior.transcriptionLanguage, sha256Hash: prior.sha256Hash
                    ))
                    return uid
                }
            }
            if let ids = note.mediaAttachmentIds {
                var cloned = [MediaAttachment]()
                for id in ids {
                    try checkConnection()
                    guard let original = media.mediaAttachments[id], original.noteId == copies[note.id],
                          let url = media.getMediaURL(for: original, version: .original) else { throw Failure.invalidAttachment }
                    let uid = UUID()
                    let item = MediaAttachment(
                        id: uid, noteId: note.id, type: original.type,
                        originalFileName: "\(uid)_original.\(try fileExtension(original.originalFileName))",
                        fileSize: original.fileSize, duration: original.duration, createdAt: original.createdAt,
                        textOverlay: original.textOverlay, displayOrder: original.displayOrder
                    )
                    cloned.append(try await media.processAndStore(media: item, data: readLocal(url)))
                }
                result[i].mediaAttachmentIds = cloned.map(\.id)
                result[i].mediaAttachments = cloned
            }
        }
        return result
    }

    /// Attachment text travels only inside the authenticated note body.
    func payload(_ note: DayNote, formatter: SyncDataFormatter) throws -> Data {
        let data = try formatter.prepareSyncDataSync(notes: [note])
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["notes"] as? [[String: Any]], var row = rows.first else { throw Failure.invalidBackup }
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        row["audioMetadata"] = audio.loadRecordings(ids: note.audioRecordingIds ?? []).map { record in
            var item = ["id": record.id.uuidString]
            item["transcription"] = record.transcription
            return item
        }
        row["mediaMetadata"] = (note.mediaAttachmentIds ?? []).compactMap { id -> [String: Any]? in
            guard let attachment = media.mediaAttachments[id] else { return nil }
            var item: [String: Any] = ["id": id.uuidString, "type": attachment.type.rawValue,
                                      "createdAt": clock.string(from: attachment.createdAt)]
            item["duration"] = attachment.duration
            item["textOverlay"] = attachment.textOverlay
            return item
        }
        root["notes"] = [row]
        return try JSONSerialization.data(withJSONObject: root)
    }

    func transfer(notes: [DayNote], uploads: Set<UUID>, transcripts: [UUID: String],
                  mediaMetadata: [UUID: [String: Any]], publishing: Bool, revision: inout GitHubRevision,
                  checkConnection: () throws -> Void) async throws {
        try checkConnection()
        // Validate ownership before any download can overwrite a different
        // note's metadata. Conflict copies have already received fresh IDs.
        var voices = Set<UUID>(), images = Set<UUID>()
        for note in notes {
            for id in note.audioRecordingIds ?? [] {
                guard voices.insert(id).inserted else { throw Failure.invalidAttachment }
                if let existing = audio.loadRecordings(ids: [id]).first, existing.noteId != note.id {
                    throw Failure.invalidAttachment
                }
            }
            for id in note.mediaAttachmentIds ?? [] {
                guard images.insert(id).inserted else { throw Failure.invalidAttachment }
                if let existing = media.mediaAttachments[id], existing.noteId != note.id {
                    throw Failure.invalidAttachment
                }
            }
        }
        let manifestPath = ".2lab-manifest.json"
        var previous = MediaSyncManifest()
        if revision.files[manifestPath] != nil, publishing || notes.contains(where: \.hasMediaAttachments) {
            previous = try MediaSyncManifest.load(from: await revision.data(manifestPath))
            guard previous.version == SyncFormatVersion.mediaManifest else { throw Failure.invalidBackup }
        }
        var current = MediaSyncManifest()
        var audioIndex = [String: String]()
        for path in revision.files.keys where path.hasPrefix("audio/") && path.hasSuffix(".json") {
            let key = path.split(separator: "/").suffix(2).joined(separator: "/").lowercased()
            guard audioIndex.updateValue(path, forKey: key) == nil else { throw Failure.invalidAttachment }
        }
        for note in notes {
            try checkConnection()
            for id in note.audioRecordingIds ?? [] {
                try checkConnection()
                let index = "\(note.id)/\(id).json".lowercased()
                let existing = audio.loadRecordings(ids: [id]).first
                let url = existing.map { StorageLocation.recordings().appendingPathComponent($0.fileName) }
                if let existing, let url, FileManager.default.fileExists(atPath: url.path) {
                    if audioIndex[index] == nil {
                        guard publishing else { throw Failure.invalidAttachment }
                        try await uploadAudio(existing, noteID: note.id, file: url, revision: &revision)
                    }
                } else {
                    guard let path = audioIndex[index] else { throw Failure.invalidAttachment }
                    let text = existing == nil ? transcripts[id] : (existing?.transcription ?? "")
                    try await fetchAudio(id, note: note, path: path, transcript: text,
                                         revision: revision, checkConnection: checkConnection)
                }
            }
            for id in note.mediaAttachmentIds ?? [] {
                try checkConnection()
                let entries = previous.entriesForNote(note.id)?.filter { $0.attachmentId == id && $0.version == "original" } ?? []
                guard entries.count <= 1 else { throw Failure.invalidAttachment }
                let entry = entries.first
                let local = media.mediaAttachments[id]
                let localURL = local.flatMap { media.getMediaURL(for: $0, version: .original) }
                    .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                if let entry, revision.files[entry.remotePath] != nil {
                    guard entry.remotePath.hasPrefix("media/") else { throw Failure.invalidAttachment }
                    if localURL == nil {
                        // Repair a missing original without discarding an unsent local caption.
                        var attributes = mediaMetadata[id] ?? [:]
                        if let local { attributes["textOverlay"] = local.textOverlay ?? "" }
                        try await fetchMedia(entry, note: note, attributes: attributes,
                                             overlay: previous.textOverlay(for: id), revision: revision,
                                             checkConnection: checkConnection)
                    }
                    current.addMediaEntry(noteId: note.id, attachmentId: id, version: .original,
                                          hash: entry.hash, remotePath: entry.remotePath,
                                          originalFileName: entry.originalFileName, fileSize: entry.fileSize)
                } else if let local, let localURL, publishing {
                    let bytes = try readLocal(localURL)
                    let hash = GitHubSyncCoordinator.hash(bytes)
                    let ext = try fileExtension(local.originalFileName)
                    let month = PathBuilder.shared.note(noteId: note.id, date: local.createdAt)
                        .split(separator: "/").dropFirst().prefix(2).joined(separator: "/")
                    let path = previous.hashEntry(for: hash)?.remotePath ?? current.hashEntry(for: hash)?.remotePath ??
                        "media/\(month)/\(hash).\(ext)"
                    guard path.hasPrefix("media/") else { throw Failure.invalidAttachment }
                    if revision.files[path] == nil { try await revision.put(path, codec.seal(bytes)) }
                    current.addMediaEntry(noteId: note.id, attachmentId: id, version: .original,
                                          hash: hash, remotePath: path, originalFileName: "\(id)_original.\(ext)",
                                          fileSize: Int64(bytes.count))
                } else {
                    throw Failure.invalidAttachment
                }
                // Keep legacy-only annotations readable until their note is
                // republished with captions inside its encrypted payload.
                if !uploads.contains(note.id), mediaMetadata[id] == nil,
                   let overlay = previous.textOverlay(for: id), local == nil || local?.textOverlay == overlay {
                    current.addTextOverlay(attachmentId: id, text: overlay)
                }
            }
        }
        try checkConnection()
        if publishing { try await revision.put(manifestPath, current.save()) }
    }

    private func fileExtension(_ name: String) throws -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        guard ext.range(of: "^[a-z0-9]{1,8}$", options: .regularExpression) != nil else { throw Failure.invalidAttachment }
        return ext
    }

    private func readLocal(_ url: URL) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty, data.count <= 100_000_000 else { throw Failure.invalidAttachment }
        return data
    }

    private func uploadAudio(_ recording: AudioRecording, noteID: UUID, file: URL, revision: inout GitHubRevision) async throws {
        let data = try readLocal(file)
        let name = "recording_\(recording.id).\(try fileExtension(recording.fileName))"
        let path = PathBuilder.shared.audio(noteId: noteID.uuidString, fileName: name, createdAt: recording.createdAt)
        let metaPath = PathBuilder.shared.audioRecordingMetadata(
            noteId: noteID.uuidString, recordingId: recording.id.uuidString, createdAt: recording.createdAt
        )
        // Transcript belongs in the encrypted payload, never in the plaintext index.
        let meta = AudioRecordingBackup(id: recording.id.uuidString, noteId: noteID.uuidString,
                                        fileName: name, duration: recording.duration, fileSize: Int64(data.count),
                                        createdAt: recording.createdAt, transcription: "", transcriptionLanguage: nil,
                                        sha256Hash: GitHubSyncCoordinator.hash(data))
        try await revision.put(path, codec.seal(data))
        try await revision.put(metaPath, JSONEncoder().encode(meta))
    }

    private func fetchAudio(_ id: UUID, note: DayNote, path: String, transcript: String?,
                            revision: GitHubRevision, checkConnection: () throws -> Void) async throws {
        let meta = try JSONDecoder().decode(AudioRecordingBackup.self, from: await revision.data(path))
        guard UUID(uuidString: meta.id) == id, UUID(uuidString: meta.noteId) == note.id,
              !meta.fileName.contains("/"), !meta.fileName.contains("\\") else { throw Failure.invalidAttachment }
        let source = (path as NSString).deletingLastPathComponent + "/" + meta.fileName
        let bytes = try codec.open(await revision.data(source))
        let hash = GitHubSyncCoordinator.hash(bytes)
        guard !bytes.isEmpty, bytes.count == meta.fileSize,
              meta.sha256Hash?.lowercased() == hash || meta.sha256Hash?.isEmpty != false else { throw Failure.invalidAttachment }
        try checkConnection()
        let name = "recording_\(UUID()).\(try fileExtension(meta.fileName))"
        let target = StorageLocation.recordings().appendingPathComponent(name)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: target, options: .atomic)
        let recording = AudioRecording(
            id: id, noteId: note.id, fileName: name, duration: meta.duration, fileSize: Int64(bytes.count),
            createdAt: meta.createdAt, transcription: transcript == "" ? nil : (transcript ?? meta.transcription),
            transcriptionLanguage: meta.transcriptionLanguage, sha256Hash: hash
        )
        audio.saveRecording(recording)
        guard audio.loadRecordings(ids: [id]).first?.fileName == name else {
            try? FileManager.default.removeItem(at: target)
            throw Failure.invalidAttachment
        }
    }

    private func fetchMedia(_ entry: MediaSyncManifest.MediaEntry, note: DayNote, attributes: [String: Any], overlay: String?,
                            revision: GitHubRevision, checkConnection: () throws -> Void) async throws {
        guard entry.remotePath.hasPrefix("media/") else { throw Failure.invalidAttachment }
        let bytes = try codec.open(await revision.data(entry.remotePath))
        guard !bytes.isEmpty, bytes.count == entry.fileSize,
              GitHubSyncCoordinator.hash(bytes) == entry.hash.lowercased() else { throw Failure.invalidAttachment }
        let ext = try fileExtension(entry.remotePath)
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let video = attributes["type"] as? String == "video" || ["mp4", "mov", "m4v", "webm"].contains(ext)
        let item = MediaAttachment(
            id: entry.attachmentId, noteId: note.id, type: video ? .video : .image,
            originalFileName: "\(UUID())_original.\(ext)", fileSize: Int64(bytes.count),
            duration: attributes["duration"] as? Double,
            createdAt: (attributes["createdAt"] as? String).flatMap(clock.date(from:)) ?? note.date,
            textOverlay: attributes["textOverlay"] as? String ?? overlay
        )
        try checkConnection()
        let stored = try await media.processAndStore(media: item, data: bytes)
        try checkConnection()
        guard stored.id == item.id, media.mediaAttachments[stored.id]?.noteId == note.id,
              let url = media.getMediaURL(for: stored, version: .original),
              FileManager.default.fileExists(atPath: url.path) else { throw Failure.invalidAttachment }
    }
}
#endif
