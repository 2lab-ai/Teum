import Foundation

public protocol ITranscriptionService {
    var isTranscribing: Bool { get }
    var transcriptionProgress: Double { get }

    func transcribeAudioFile(at url: URL, language: String?) async throws -> String
}
