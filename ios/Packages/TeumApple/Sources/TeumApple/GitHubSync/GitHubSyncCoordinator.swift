#if !EXTENSION
import CryptoKit
import Foundation
import TeumCore

/// A pass reads a single revision, stages attachments, merges into the unchanged
/// local book, and advances the remote branch only if no other writer beat us.
@MainActor
final class GitHubSyncCoordinator {
    typealias Failure = GitHubRevision.Failure
    private struct Checkpoint: Codable {
        let includesAnnotations: Bool
        var lastHead: String?
        var verifiedAt: Date?
        let marker: String
        let digests: [UUID: String]
        let blobs: [UUID: String]
    }

    private let notes: any DayNoteProviding
    private let audio: IAudioMetadataService
    private let media: IMediaService
    private let defaults: UserDefaults
    private let api: GitHubAPI
    private let formatter: SyncDataFormatter

    init(notes: any DayNoteProviding, audio: IAudioMetadataService, media: IMediaService,
         defaults: UserDefaults = .standard, api: GitHubAPI) {
        self.notes = notes
        self.audio = audio
        self.media = media
        self.defaults = defaults
        self.api = api
        formatter = SyncDataFormatter(dayNoteManager: notes)
    }

    static func checkpointKey(_ owner: String, _ repo: String) -> String {
        "teum.sync.checkpoint.\(owner.lowercased())/\(repo.lowercased())"
    }

    func isLocallyCurrent(owner: String, repo: String) throws -> Bool {
        guard let data = defaults.data(forKey: Self.checkpointKey(owner, repo)),
              let saved = try? JSONDecoder().decode(Checkpoint.self, from: data),
              saved.includesAnnotations else { return false }
        return try fingerprints(notes.restoreSnapshot().notes) == saved.digests
    }

    // A short-lived hint only. A write, manual refresh or periodic verification
    // always goes through the full private-repository and snapshot checks.
    static func unchanged(api: GitHubAPI, owner: String, repo: String, token: String,
                          defaults: UserDefaults = .standard) async throws -> Bool {
        let key = checkpointKey(owner, repo)
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(Checkpoint.self, from: data),
              let head = saved.lastHead, let verified = saved.verifiedAt,
              (0..<300).contains(Date().timeIntervalSince(verified)),
              owner.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil,
              repo.range(of: "^mono-backup-[A-Za-z0-9_.-]+$", options: .regularExpression) != nil,
              let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/commits?per_page=1")
        else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let tagKey = key + ".validator"
        let previous = defaults.dictionary(forKey: tagKey) as? [String: String]
        let etag = previous?["head"] == head ? previous?["etag"] : nil
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        let (body, response) = try await api.client.send(request)
        try Task.checkCancellation()
        guard defaults.data(forKey: key) == data else { return false }
        if response.statusCode == 304 { return etag != nil }
        guard response.statusCode == 200 else { throw GitHubAPIError.httpError(statusCode: response.statusCode) }
        guard let tips = try JSONSerialization.jsonObject(with: body) as? [[String: Any]],
              tips.first?["sha"] as? String == head else { return false }
        if let tag = response.value(forHTTPHeaderField: "ETag") {
            defaults.set(["head": head, "etag": tag], forKey: tagKey)
        }
        return true
    }

    static func hash(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private func fingerprints(_ notes: [DayNote], transcripts: [UUID: String]? = nil,
                              overlays: [UUID: String]? = nil) throws -> [UUID: String] {
        let voices = transcripts ?? audio.loadAllRecordings().reduce(into: [UUID: String]()) {
            $0[$1.id] = $1.transcription
        }
        let captions = overlays ?? media.mediaAttachments.compactMapValues(\.textOverlay)
        var result = [UUID: String]()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for note in notes where note.isVisible {
            let fields: [Any] = [
                formatter.string(from: note.date), note.text,
                (note.audioRecordingIds ?? []).map(\.uuidString),
                (note.mediaAttachmentIds ?? []).map(\.uuidString),
                note.transcriptionStatus?.rawValue ?? "",
                (note.audioRecordingIds ?? []).map { voices[$0] ?? "" },
                (note.mediaAttachmentIds ?? []).map { captions[$0] ?? "" },
            ]
            guard result[note.id] == nil else { throw Failure.invalidBackup }
            result[note.id] = Self.hash(try JSONSerialization.data(withJSONObject: fields))
        }
        return result
    }

    func synchronize(owner: String, repo: String, token: String, seed: String, creating: Bool,
                     stillConnected: () -> Bool) async throws -> (count: Int, conflicts: Int) {
        func checkConnection() throws {
            try Task.checkCancellation()
            guard stillConnected() else { throw Failure.changed }
        }
        try checkConnection()
        let snapshot = try notes.restoreSnapshot()
        let local = try fingerprints(snapshot.notes)
        let codec = try await Task.detached { try BackupCodec(seed: seed) }.value
        try checkConnection()
        var revision = try await GitHubRevision(api: api, owner: owner, repo: repo, token: token)
        try checkConnection()
        let markerPath = BackupConfig.FilePaths.markerFile
        let marker: String
        if creating {
            guard revision.files.keys.allSatisfy({ $0 == "README.md" }) else { throw Failure.invalidRepository }
            marker = try await revision.put(markerPath, codec.seal(BackupMarkerFile().toData()))
        } else {
            guard let sha = revision.files[markerPath] else { throw Failure.invalidBackup }
            let bytes = try await revision.data(markerPath)
            let info = try BackupMarkerFile.from(data: codec.open(bytes))
            guard info.version == SyncFormatVersion.manifest, info.encryption.algorithm == "AES-256-GCM",
                  info.encryption.keyDerivation == "BIP39" else { throw Failure.invalidBackup }
            marker = sha
        }

        let key = Self.checkpointKey(owner, repo)
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Checkpoint.self, from: $0) }
        let base = !creating && saved?.marker == marker && saved?.includesAnnotations == true ? saved : nil
        var paths = [UUID: String](), blobs = [UUID: String](), remote = [UUID: String]()
        var fetched = [UUID: DayNote]()
        var transcripts = [UUID: String]()
        var mediaMetadata = [UUID: [String: Any]]()
        for (path, sha) in revision.files where path.hasPrefix("notes/") && path.hasSuffix(".enc") {
            try checkConnection()
            let parts = path.split(separator: "/")
            guard parts.count == 4, parts[1].count == 4, parts[2].count == 2,
                  let id = UUID(uuidString: String(parts[3].dropLast(4))), paths[id] == nil
            else { throw Failure.incompleteTree }
            paths[id] = path
            blobs[id] = sha
            if let base, base.blobs[id] == sha, let digest = base.digests[id] {
                remote[id] = digest
                continue
            }
            let body = try codec.open(await revision.data(path))
            let parsed = try formatter.parseBackupData(body)
            guard parsed.notes.count == 1, let note = parsed.notes.first, note.id == id, note.isVisible
            else { throw Failure.invalidBackup }
            fetched[id] = note
            if note.hasAudioRecording || note.hasMediaAttachments {
                guard let root = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                      let rows = root["notes"] as? [[String: Any]], let row = rows.first else { throw Failure.invalidBackup }
                for entry in row["audioMetadata"] as? [[String: Any]] ?? [] {
                    guard let rawID = entry["id"] as? String, let uid = UUID(uuidString: rawID),
                          note.audioRecordingIds?.contains(uid) == true, transcripts[uid] == nil
                    else { throw Failure.invalidAttachment }
                    transcripts[uid] = entry["transcription"] as? String ?? ""
                }
                for entry in row["mediaMetadata"] as? [[String: Any]] ?? [] {
                    guard let rawID = entry["id"] as? String, let uid = UUID(uuidString: rawID),
                          note.mediaAttachmentIds?.contains(uid) == true, mediaMetadata[uid] == nil
                    else { throw Failure.invalidAttachment }
                    mediaMetadata[uid] = entry
                }
            }
        }
        let overlays = mediaMetadata.mapValues { $0["textOverlay"] as? String ?? "" }
        remote.merge(try fingerprints(Array(fetched.values), transcripts: transcripts, overlays: overlays)) { _, new in new }
        // A partial tree must never turn a missing file into a local deletion.
        // Older nonempty backups may predate the single-commit note count.
        let missing = base?.digests.keys.contains { paths[$0] == nil } ?? false
        if !creating {
            if let index = ["metadata.json", "manifest.json"].first(where: { revision.files[$0] != nil }) {
                let metadata = try await revision.data(index)
                guard let info = try JSONSerialization.jsonObject(with: metadata) as? [String: Any]
                else { throw Failure.incompleteTree }
                if missing || remote.isEmpty || info["syncType"] as? String == "single_commit" {
                    guard info["noteCount"] as? Int == remote.count,
                          info["version"] as? String == SyncFormatVersion.manifest
                    else { throw Failure.incompleteTree }
                }
            } else if missing || remote.isEmpty {
                throw Failure.incompleteTree
            }
        }
        try checkConnection()
        let plan = try NoteSyncPlan.resolve(base: base?.digests ?? [:], local: local, remote: remote)
        let merge = try plan.merging(snapshot, fetched: fetched)
        let attachments = SyncAttachments(audio: audio, media: media, codec: codec)
        let mergedNotes = try await attachments.copyFiles(in: merge.notes, copies: merge.copies, checkConnection: checkConnection)
        let visible = mergedNotes.filter(\.isVisible)
        let publishing = creating || !merge.uploads.isEmpty || !merge.deletions.isEmpty
        let needsFiles = visible.contains { $0.hasAudioRecording || $0.hasMediaAttachments }
        if needsFiles || publishing {
            try await attachments.transfer(notes: visible, uploads: merge.uploads, transcripts: transcripts,
                                           mediaMetadata: mediaMetadata, publishing: publishing,
                                           revision: &revision, checkConnection: checkConnection)
        }

        try checkConnection()
        for id in merge.deletions {
            guard let path = paths[id] else { throw Failure.incompleteTree }
            revision.remove(path)
            blobs.removeValue(forKey: id)
        }
        for note in visible where merge.uploads.contains(note.id) {
            try checkConnection()
            let path = PathBuilder.shared.note(noteId: note.id, date: note.date)
            if let previous = paths[note.id], previous != path { revision.remove(previous) }
            let plain = try attachments.payload(note, formatter: formatter)
            blobs[note.id] = try await revision.put(path, codec.seal(plain))
        }
        if publishing {
            try checkConnection()
            let metadata: [String: Any] = [
                "version": SyncFormatVersion.manifest, "syncType": "single_commit",
                "syncDate": ISO8601DateFormatter().string(from: Date()), "noteCount": visible.count,
            ]
            try await revision.put("metadata.json", JSONSerialization.data(withJSONObject: metadata))
        }

        let incoming = plan.actions.compactMap { action -> DayNote? in
            guard action.kind == .pull || action.kind == .conflict else { return nil }
            return fetched[action.id]
        }
        if !incoming.isEmpty || mergedNotes != snapshot.notes { try await revision.verifyHead() }
        try Task.checkCancellation()
        guard stillConnected(), try notes.restoreSnapshot() == snapshot,
              try fingerprints(snapshot.notes) == local else { throw Failure.changed }
        // Persist both sides of a conflict before exposing its new UUID remotely.
        // A rejected push can now be retried as a normal local addition.
        if mergedNotes != snapshot.notes {
            try notes.replaceAllNotes(with: mergedNotes, ifUnchanged: snapshot)
        }
        try attachments.applyAnnotations(to: incoming, transcripts: transcripts, overlays: overlays)
        // Freeze the installed annotation values before yielding to GitHub. Edits
        // that race with the reference update must appear in the next pass.
        var checkpoint = Checkpoint(includesAnnotations: true, marker: marker,
                                    digests: try fingerprints(visible), blobs: blobs)
        checkpoint.lastHead = try await revision.commit(stillConnected: stillConnected)
        try checkConnection()
        checkpoint.verifiedAt = Date()
        defaults.set(try JSONEncoder().encode(checkpoint), forKey: key)
        return (visible.count, merge.copies.count)
    }
}
#endif
