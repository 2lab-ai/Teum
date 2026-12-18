#if !EXTENSION
    import TeumCore
    import Foundation

    /// Unified data formatter for GitHub sync operations
    /// Handles symmetric parsing and formatting of backup data with versioning support
    public final class SyncDataFormatter {
        private let dayNoteManager: any DayNoteProviding

        public init(dayNoteManager: any DayNoteProviding) {
            self.dayNoteManager = dayNoteManager
        }

        // Convenience for tests/validation without instance context
        public static func needsVersionMigration(_ data: Data) -> Bool {
            guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            guard let version = payload[Keys.version] as? String else { return true }
            return version != Version.current
        }

        // MARK: - Constants

        private enum Version {
            // Single canonical sync-payload format. Older payloads (pre-2.0) are
            // rejected by `needsVersionMigration`, not migrated (zero-compat policy).
            static let current = "2.0"
        }

        private enum Keys {
            static let version = "version"
            static let timestamp = "timestamp"
            static let notes = "notes"
            static let ddays = "ddays"
            static let hasAudioContent = "hasAudioContent"
            static let hasMediaContent = "hasMediaContent"

            // Note keys
            static let id = "id"
            static let date = "date"
            static let text = "text"
            static let charCount = "charCount"
            static let audioRecordingIds = "audioRecordingIds"
            static let audioMetadata = "audioMetadata"
            static let transcriptionStatus = "transcriptionStatus"
            static let mediaAttachmentIds = "mediaAttachmentIds"
            static let mediaCount = "mediaCount"

            // Audio metadata keys
            static let fileName = "fileName"
            static let duration = "duration"
            static let fileSize = "fileSize"
            static let createdAt = "createdAt"
            static let transcription = "transcription"
        }

        private let dateFormatter: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        private let jsonEncoder: JSONEncoder = {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return encoder
        }()

        private let jsonDecoder: JSONDecoder = {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return decoder
        }()

        // MARK: - Formatting (Notes → Data)

        /// Prepare sync data from notes with full metadata
        public func prepareSyncData(notes: [DayNote], includeAudioMetadata: Bool = true) async throws -> Data {
            var notesData: [[String: Any]] = []

            for note in notes {
                var noteDict = prepareNoteData(note)

                // Add audio metadata if requested and available
                if includeAudioMetadata, let audioIds = note.audioRecordingIds, !audioIds.isEmpty {
                    let audioMetadata = await fetchAudioMetadata(for: note.id)
                    noteDict[Keys.audioMetadata] = audioMetadata
                }

                notesData.append(noteDict)
            }

            let syncPayload = createSyncPayload(notes: notesData, originalNotes: notes)
            return try encodeToNormalizedJSON(syncPayload)
        }

        /// Prepare sync data without async audio metadata (for quick sync)
        public func prepareSyncDataSync(notes: [DayNote]) throws -> Data {
            let notesData = notes.map { prepareNoteData($0) }
            let syncPayload = createSyncPayload(notes: notesData, originalNotes: notes)
            return try encodeToNormalizedJSON(syncPayload)
        }

        private func prepareNoteData(_ note: DayNote) -> [String: Any] {
            var noteDict: [String: Any] = [
                Keys.id: note.id.uuidString,
                Keys.date: dateFormatter.string(from: note.date),
                Keys.text: note.text,
                Keys.charCount: note.charCount,
            ]

            // Add audio IDs if present
            if let audioIds = note.audioRecordingIds, !audioIds.isEmpty {
                noteDict[Keys.audioRecordingIds] = audioIds.map(\.uuidString)
            }

            // Add transcription status
            if let transcriptionStatus = note.transcriptionStatus {
                noteDict[Keys.transcriptionStatus] = transcriptionStatus.rawValue
            }

            // Add media metadata
            if let attachmentIds = note.mediaAttachmentIds, !attachmentIds.isEmpty {
                noteDict[Keys.mediaAttachmentIds] = attachmentIds.map(\.uuidString)
                noteDict[Keys.mediaCount] = attachmentIds.count
            }

            return noteDict
        }

        private func createSyncPayload(notes: [[String: Any]], originalNotes: [DayNote]) -> [String: Any] {
            // Use a fixed timestamp for the sync operation to avoid spurious changes
            // The timestamp is still unique per sync operation but stable within the operation
            let syncTimestamp = dateFormatter.string(from: Date())

            return [
                Keys.version: Version.current,
                Keys.timestamp: syncTimestamp,
                Keys.notes: notes,
                Keys.ddays: [], // Future enhancement
                Keys.hasAudioContent: originalNotes.contains { $0.hasAudioRecording },
                Keys.hasMediaContent: originalNotes.contains { $0.hasMediaAttachments },
            ]
        }

        /// Encode payload to normalized JSON with sorted keys
        private func encodeToNormalizedJSON(_ payload: [String: Any]) throws -> Data {
            // Convert to a Codable structure for proper encoding
            struct SyncPayload: Codable {
                let version: String
                let timestamp: String
                let notes: [[String: AnyCodable]]
                let ddays: [AnyCodable]
                let hasAudioContent: Bool
                let hasMediaContent: Bool
            }

            let codablePayload = SyncPayload(
                version: payload[Keys.version] as? String ?? Version.current,
                timestamp: payload[Keys.timestamp] as? String ?? dateFormatter.string(from: Date()),
                notes: (payload[Keys.notes] as? [[String: Any]] ?? []).map { note in
                    note.mapValues { AnyCodable($0) }
                },
                ddays: [],
                hasAudioContent: payload[Keys.hasAudioContent] as? Bool ?? false,
                hasMediaContent: payload[Keys.hasMediaContent] as? Bool ?? false
            )

            return try jsonEncoder.encode(codablePayload)
        }

        @MainActor
        private func fetchAudioMetadata(for noteId: UUID) async -> [[String: Any]] {
            let recordings = dayNoteManager.audioRecordings(for: noteId)
            return recordings.map { recording in
                var metadata: [String: Any] = [
                    Keys.id: recording.id.uuidString,
                    Keys.fileName: recording.fileName,
                    Keys.duration: recording.duration,
                    Keys.fileSize: recording.fileSize,
                    Keys.createdAt: dateFormatter.string(from: recording.createdAt),
                ]
                if let transcription = recording.transcription {
                    metadata[Keys.transcription] = transcription
                }
                return metadata
            }
        }

        // MARK: - Parsing (Data → Notes)

        /// Parse backup data into notes
        public func parseBackupData(_ data: Data) throws -> ParsedBackupData {
            guard let syncPayload = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw FormatError.invalidPayloadFormat
            }

            // Accept only the current payload identifier.
            guard let version = syncPayload[Keys.version] as? String, version == Version.current else {
                throw FormatError.invalidPayloadFormat // treated as error: missing version
            }

            // Parse notes array
            guard let notesArray = syncPayload[Keys.notes] as? [[String: Any]] else {
                throw FormatError.missingNotesArray
            }

            let notes = try parseNotes(from: notesArray)

            return ParsedBackupData(
                notes: notes,
                version: version,
                hasAudioContent: syncPayload[Keys.hasAudioContent] as? Bool ?? false,
                hasMediaContent: syncPayload[Keys.hasMediaContent] as? Bool ?? false,
                timestamp: parseTimestamp(from: syncPayload[Keys.timestamp])
            )
        }

        private func parseNotes(from notesArray: [[String: Any]]) throws -> [DayNote] {
            var restoredNotes: [DayNote] = []

            for noteData in notesArray {
                guard let note = parseNote(from: noteData) else {
                    throw FormatError.invalidPayloadFormat
                }
                restoredNotes.append(note)
            }

            if restoredNotes.isEmpty, !notesArray.isEmpty {
                throw FormatError.noValidNotes
            }

            return restoredNotes
        }

        private func parseNote(from noteData: [String: Any]) -> DayNote? {
            guard let dateString = noteData[Keys.date] as? String,
                  let text = noteData[Keys.text] as? String,
                  let charCount = noteData[Keys.charCount] as? Int,
                  let date = dateFormatter.date(from: dateString)
            else {
                return nil
            }

            // Parse UUID
            guard let rawID = noteData[Keys.id] as? String, let noteId = UUID(uuidString: rawID) else { return nil }

            // Parse audio IDs
            var audioRecordingIds: [UUID]?
            if let raw = noteData[Keys.audioRecordingIds] {
                guard let strings = raw as? [String] else { return nil }
                let ids = strings.compactMap(UUID.init(uuidString:))
                guard ids.count == strings.count else { return nil }
                audioRecordingIds = ids
            }

            // Parse transcription status
            var transcriptionStatus: TranscriptionStatus?
            if let statusString = noteData[Keys.transcriptionStatus] as? String {
                transcriptionStatus = TranscriptionStatus(rawValue: statusString)
            }

            // Parse media attachment IDs
            var mediaAttachmentIds: [UUID]?
            if let raw = noteData[Keys.mediaAttachmentIds] {
                guard let strings = raw as? [String] else { return nil }
                let ids = strings.compactMap(UUID.init(uuidString:))
                guard ids.count == strings.count else { return nil }
                mediaAttachmentIds = ids
            }

            return DayNote(
                id: noteId,
                date: date,
                text: text,
                audioRecordingIds: audioRecordingIds,
                transcriptionStatus: transcriptionStatus,
                mediaAttachmentIds: mediaAttachmentIds
            )
        }

        private func parseTimestamp(from value: Any?) -> Date? {
            guard let timestampString = value as? String else { return nil }
            return dateFormatter.date(from: timestampString)
        }

    }

    // MARK: - Supporting Types

    public struct ParsedBackupData {
        public let notes: [DayNote]
        public let version: String
        public let hasAudioContent: Bool
        public let hasMediaContent: Bool
        public let timestamp: Date?
    }

    public enum FormatError: LocalizedError {
        case invalidPayloadFormat
        case missingNotesArray
        case noValidNotes

        public var errorDescription: String? {
            switch self {
            case .invalidPayloadFormat:
                "Invalid backup data format"
            case .missingNotesArray:
                "Backup data missing notes array"
            case .noValidNotes:
                "No valid notes found in backup data"
            }
        }
    }

    // MARK: - Helper Types for JSON Encoding

    /// Type-erased Codable wrapper for heterogeneous values
    struct AnyCodable: Codable {
        let value: Any

        init(_ value: Any) {
            self.value = value
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()

            if let bool = try? container.decode(Bool.self) {
                value = bool
            } else if let int = try? container.decode(Int.self) {
                value = int
            } else if let double = try? container.decode(Double.self) {
                value = double
            } else if let string = try? container.decode(String.self) {
                value = string
            } else if let array = try? container.decode([AnyCodable].self) {
                value = array.map(\.value)
            } else if let dictionary = try? container.decode([String: AnyCodable].self) {
                value = dictionary.mapValues { $0.value }
            } else {
                value = NSNull()
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()

            switch value {
            case let bool as Bool:
                try container.encode(bool)
            case let int as Int:
                try container.encode(int)
            case let double as Double:
                try container.encode(double)
            case let string as String:
                try container.encode(string)
            case let array as [Any]:
                try container.encode(array.map { AnyCodable($0) })
            case let dictionary as [String: Any]:
                try container.encode(dictionary.mapValues { AnyCodable($0) })
            case let uuid as UUID:
                try container.encode(uuid.uuidString)
            case is NSNull:
                try container.encodeNil()
            default:
                let context = EncodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "Cannot encode value of type \(type(of: value))"
                )
                throw EncodingError.invalidValue(value, context)
            }
        }
    }

#endif
