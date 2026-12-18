import Foundation

/// Domain-level abstraction for MediaManager
public protocol IMediaManager: AnyObject {
    var mediaAttachments: [UUID: MediaAttachment] { get }
    func getAttachments(for noteId: UUID) -> [MediaAttachment]
    func getMediaURL(for attachment: MediaAttachment, version: MediaVersion) -> URL?
    func getMediaFilePath(for mediaId: UUID) -> URL?
    func saveMediaAttachments()
    func addMediaAttachment(_ attachment: MediaAttachment)
}
