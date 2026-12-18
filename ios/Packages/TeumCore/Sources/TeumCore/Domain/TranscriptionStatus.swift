import Foundation

public enum TranscriptionStatus: String, Codable, Sendable {
    case pending
    case processing
    case completed
    case failed
}
