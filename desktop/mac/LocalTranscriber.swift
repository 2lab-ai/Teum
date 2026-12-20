import AVFoundation
import Foundation
import Speech

/// Decode only one recognition window at a time, off the UI thread.
/// No temporary recording or converted audio is written to disk.
private actor SpeechWindows {
    private let file: AVAudioFile

    init(url: URL) throws {
        file = try AVAudioFile(forReading: url)
    }

    private func next() throws -> AVAudioPCMBuffer? {
        let format = file.processingFormat
        let remaining = file.length - file.framePosition
        guard remaining > 0 else { return nil }
        let frames = min(remaining, AVAudioFramePosition(format.sampleRate * 45))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        return buffer.frameLength > 0 ? buffer : nil
    }

    func transcribe() async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR")) else {
            throw CocoaError(.featureUnsupported)
        }
        var parts: [String] = []
        while let buffer = try next() {
            let text = try await recognize(buffer, using: recognizer)
            if !text.isEmpty { parts.append(text) }
        }
        return parts.joined(separator: " ")
    }

    private func recognize(_ buffer: AVAudioPCMBuffer, using recognizer: SFSpeechRecognizer) async throws -> String {
        // Recheck availability before every window. Never fall back to server recognition.
        guard recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            throw CocoaError(.featureUnsupported)
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let task = recognizer.recognitionTask(with: request) { @Sendable result, error in
            if let result, result.isFinal {
                continuation.yield(result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines))
                continuation.finish()
            } else if let error {
                let reason = error as NSError
                if reason.domain == "kAFAssistantErrorDomain", reason.code == 1110 {
                    continuation.yield("")
                    continuation.finish()
                } else {
                    continuation.finish(throwing: error)
                }
            }
        }
        // A missing Speech callback must not hold subsequent notes in the queue.
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
            continuation.finish(throwing: URLError(.timedOut))
        }
        defer {
            timeout.cancel()
            task.cancel()
            continuation.finish()
        }
        request.append(buffer)
        request.endAudio()
        for try await text in stream { return text }
        throw CancellationError()
    }
}

@MainActor
final class LocalTranscriber {
    // Serialize concurrent notes without delaying a subsequent microphone session.
    private var tail: Task<Void, Never>?

    var needsAuthorization: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined
    }

    func requestAccess() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            return status == .authorized
        @unknown default:
            return false
        }
    }

    /// The app checks authorization before this boundary. Both engines are local only.
    nonisolated static func transcribeAuthorizedFile(_ url: URL) async throws -> String {
        #if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
        if #available(macOS 26.0, *) {
            do {
                let text = try await KoreanDictation.file(url)
                if !text.isEmpty { return text }
            } catch is CancellationError { throw CancellationError() }
            catch { /* Older local recognizer handles a missing asset or failed analyzer. */ }
            try Task.checkCancellation()
        }
        #endif
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw CocoaError(.fileReadNoPermission) }
        return try await SpeechWindows(url: url).transcribe()
    }

    func transcribe(_ url: URL, complete: @escaping ([String: Any]) -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            guard await requestAccess() else {
                complete(["ok": false, "code": "speechDenied", "error": "시스템 설정에서 Teum의 음성 인식을 허용해 주세요."])
                return
            }
            do {
                let text = try await Self.transcribeAuthorizedFile(url)
                guard !text.isEmpty else {
                    complete(["ok": false, "code": "empty", "error": "녹음에서 인식할 수 있는 말소리를 찾지 못했어요."])
                    return
                }
                complete(["ok": true, "text": text])
            } catch CocoaError.fileReadNoPermission {
                complete(["ok": false, "code": "speechDenied", "error": "시스템 설정에서 Teum의 음성 인식을 허용해 주세요."])
            } catch CocoaError.featureUnsupported {
                complete(["ok": false, "code": "speechUnavailable", "error": "이 Mac에서 한국어 기기 내 음성 인식을 사용할 수 없어요."])
            } catch {
                complete(["ok": false, "code": "transcriptionFailed", "error": "기기에서 녹음을 전사하지 못했어요. 잠시 후 다시 시도해 주세요."])
            }
        }
    }
}
