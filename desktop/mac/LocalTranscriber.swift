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

    func next() throws -> AVAudioPCMBuffer? {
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
}

@MainActor
final class LocalTranscriber {
    // Serialize concurrent notes without delaying a subsequent microphone session.
    private var tail: Task<Void, Never>?
    private var active: SFSpeechRecognitionTask?
    private var window: UUID?

    var needsAuthorization: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined
    }

    func authorizationStatus() -> SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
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

    func transcribe(_ url: URL, complete: @escaping ([String: Any]) -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            guard await requestAccess() else {
                complete(["ok": false, "code": "speechDenied", "error": "시스템 설정에서 Teum의 음성 인식을 허용해 주세요."])
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR")),
                  recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                complete(["ok": false, "code": "speechUnavailable", "error": "이 Mac에서 한국어 온디바이스 음성 인식을 사용할 수 없어요."])
                return
            }
            do {
                let audio = try SpeechWindows(url: url)
                var parts: [String] = []
                while let buffer = try await audio.next() {
                    let text = try await recognize(buffer, using: recognizer)
                    if !text.isEmpty { parts.append(text) }
                }
                guard !parts.isEmpty else {
                    complete(["ok": false, "code": "empty", "error": "녹음에서 인식할 수 있는 말소리를 찾지 못했어요."])
                    return
                }
                complete(["ok": true, "text": parts.joined(separator: " ")])
            } catch {
                complete(["ok": false, "code": "transcriptionFailed", "error": "기기에서 녹음을 전사하지 못했어요. 잠시 후 다시 시도해 주세요."])
            }
        }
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
        let id = UUID()
        window = id
        return try await withCheckedThrowingContinuation { continuation in
            active = recognizer.recognitionTask(with: request) { result, error in
                guard error != nil || result?.isFinal == true else { return }
                let text = result?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor in
                    guard self.window == id else { return }
                    self.window = nil
                    self.active = nil
                    if let error {
                        let reason = error as NSError
                        // An entirely silent window need not discard the rest of a long memo.
                        if reason.domain == "kAFAssistantErrorDomain", reason.code == 1110 {
                            continuation.resume(returning: "")
                        } else {
                            continuation.resume(throwing: error)
                        }
                    } else {
                        continuation.resume(returning: text ?? "")
                    }
                }
            }
            request.append(buffer)
            request.endAudio()
        }
    }
}
