import Foundation
import TeumNative

public struct DayNote: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var date: Date
    public var text: String {
        didSet { charCount = Self.characterCount(of: text) }
    }

    /// Characters of the text without leading and trailing whitespace. Always derived from `text`:
    /// set by the initializer, on every change of `text`, and recomputed when decoding (a stored
    /// value is never trusted). See `.prd/05-notes.md`.
    public private(set) var charCount: Int

    // Audio recording support
    public var audioRecordingIds: [UUID]?
    public var transcriptionStatus: TranscriptionStatus?

    // Media attachment support
    public var mediaAttachmentIds: [UUID]?
    public var mediaAttachments: [MediaAttachment] = []

    // Soft delete support
    public var deletedAt: Date?

    public var hasAudioRecording: Bool {
        audioRecordingIds?.isEmpty == false
    }

    public var hasMediaAttachments: Bool {
        mediaAttachmentIds?.isEmpty == false
    }

    public var isDeleted: Bool {
        deletedAt != nil
    }

    /// Text that is more than whitespace.
    public var hasText: Bool {
        charCount > 0
    }

    /// The note says something: text, a recording or a photo.
    public var hasContent: Bool {
        visible(deleted: false)
    }

    /// The one rule for "this note counts" — shown in lists, calendars and widgets, counted for
    /// the day: not in the trash and has content. Every screen and widget uses this, never its own test.
    public var isVisible: Bool {
        visible(deleted: isDeleted)
    }

    private func visible(deleted: Bool) -> Bool {
        teum_note_visible(
            Int32(clamping: charCount), hasAudioRecording ? 1 : 0, hasMediaAttachments ? 1 : 0, deleted ? 1 : 0
        ) != 0
    }

    public static func characterCount(of text: String) -> Int {
        var text = text
        return text.withUTF8 { Int(teum_note_chars($0.baseAddress, $0.count)) }
    }

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        text: String,
        audioRecordingIds: [UUID]? = nil,
        transcriptionStatus: TranscriptionStatus? = nil,
        mediaAttachmentIds: [UUID]? = nil,
        mediaAttachments: [MediaAttachment] = [],
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.text = text
        charCount = Self.characterCount(of: text)
        self.audioRecordingIds = audioRecordingIds
        self.transcriptionStatus = transcriptionStatus
        self.mediaAttachmentIds = mediaAttachmentIds
        self.mediaAttachments = mediaAttachments
        self.deletedAt = deletedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, text, charCount, audioRecordingIds, transcriptionStatus
        case mediaAttachmentIds, mediaAttachments, deletedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        text = try c.decode(String.self, forKey: .text)
        charCount = Self.characterCount(of: text)
        audioRecordingIds = try c.decodeIfPresent([UUID].self, forKey: .audioRecordingIds)
        transcriptionStatus = try c.decodeIfPresent(TranscriptionStatus.self, forKey: .transcriptionStatus)
        mediaAttachmentIds = try c.decodeIfPresent([UUID].self, forKey: .mediaAttachmentIds)
        mediaAttachments = try c.decodeIfPresent([MediaAttachment].self, forKey: .mediaAttachments) ?? []
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
    }
}
