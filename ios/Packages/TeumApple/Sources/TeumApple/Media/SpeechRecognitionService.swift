#if os(iOS)
    import AVFoundation
    import Foundation
    import Speech
    import TeumCore

    @MainActor
    public class SpeechRecognitionService: NSObject, ObservableObject {
        public static let shared = SpeechRecognitionService()

        private var recognizer: SFSpeechRecognizer?
        private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
        private var recognitionTask: SFSpeechRecognitionTask?
        private var windowTimer: Task<Void, Never>?
        private var authorizationRequest: Task<Bool, Never>?
        private weak var writer: VoicePCMWriter?
        private var detectedLanguage: String?

        @Published public private(set) var preview = VoicePreview()
        @Published public private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined

        public func requestAuthorization() async -> Bool {
            authorizationStatus = SFSpeechRecognizer.authorizationStatus()
            guard authorizationStatus == .notDetermined else { return authorizationStatus == .authorized }
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            // Captures never interact with system privacy dialogs. The injected PCM
            // is transcribed only if the test simulator already has permission.
            if MicrophoneCapture.useFixture { return false }
            #endif
            if let authorizationRequest { return await authorizationRequest.value }
            let request = Task { @MainActor in
                await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { status in
                        continuation.resume(returning: status == .authorized)
                    }
                }
            }
            authorizationRequest = request
            let granted = await request.value
            authorizationStatus = SFSpeechRecognizer.authorizationStatus()
            authorizationRequest = nil
            return granted
        }

        public func transcribeAudioFile(at url: URL, language: String? = nil) async throws -> (text: String, detectedLanguage: String?) {
            guard url.isFileURL else { throw SpeechRecognitionError.requestCreationFailed }
            let locale = localeForLanguageCode(language ?? LanguageService.shared.currentLanguage)
            guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
                throw SpeechRecognitionError.recognizerNotAvailable
            }
            guard await requestAuthorization() else { throw SpeechRecognitionError.notAuthorized }
            guard recognizer.isAvailable else { throw SpeechRecognitionError.recognizerNotAvailable }
            let text = try await Self.transcribe(url, using: recognizer)
            detectedLanguage = recognizer.locale.language.languageCode?.identifier
            return (text, detectedLanguage)
        }

        /// Bound working memory and the length of each recognition request, never the take.
        /// Decode on the cooperative executor, keeping only one PCM window at a time.
        nonisolated private static func transcribe(_ url: URL, using recognizer: SFSpeechRecognizer) async throws -> String {
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            let frames = AVAudioFrameCount(format.sampleRate * 45)
            var parts = [String]()
            while file.framePosition < file.length {
                try Task.checkCancellation()
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
                    throw SpeechRecognitionError.requestCreationFailed
                }
                try file.read(into: buffer, frameCount: frames)
                guard buffer.frameLength > 0 else { break }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = false
                let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result, result.isFinal {
                        continuation.yield(result.bestTranscription.formattedString)
                        continuation.finish()
                    } else if let error {
                        continuation.finish(throwing: error)
                    }
                }
                // A missing Speech callback must not block the queue of later notes.
                // Apply this timeout to each 45-second request independently.
                let watchdog = Task {
                    do {
                        try await Task.sleep(for: .seconds(120))
                        continuation.finish(throwing: SpeechRecognitionError.timeout)
                    } catch { /* Normal cancellation after the final result. */ }
                }
                defer {
                    watchdog.cancel()
                    task.cancel()
                }
                request.append(buffer)
                request.endAudio()
                do {
                    for try await segment in stream {
                        let words = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !words.isEmpty { parts.append(words) }
                    }
                } catch let error as NSError where error.domain == "kAFAssistantErrorDomain" && error.code == 1110 {
                    // No speech in this window. Continue with the next one.
                    continue
                }
            }
            try Task.checkCancellation()
            guard !parts.isEmpty else { throw SpeechRecognitionError.requestCreationFailed }
            return parts.joined(separator: " ")
        }

        /// The recorder is the only microphone owner. It continues recording
        /// while authorization is pending or the on-device model is unavailable.
        func startRealtimeTranscription(for source: VoicePCMWriter, resuming: Bool = false) {
            closeWindow()
            if !resuming { preview = VoicePreview() }
            else { preview.suspend(.preparing) }
            writer = source
            windowTimer = Task { @MainActor [weak self, weak source] in
                guard let self, let source else { return }
                let granted = await requestAuthorization()
                guard !Task.isCancelled, writer === source else { return }
                guard granted else {
                    preview.suspend(.permissionRequired)
                    return
                }
                openWindow(source)
            }
        }

        private func openWindow(_ source: VoicePCMWriter) {
            guard writer === source, !source.snapshot.paused else { return }
            closeWindow()
            let locale = localeForLanguageCode(LanguageService.shared.currentLanguage)
            guard let speech = SFSpeechRecognizer(locale: locale), speech.supportsOnDeviceRecognition,
                  speech.isAvailable else {
                preview.suspend(.unavailable)
                return
            }
            recognizer = speech
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            request.addsPunctuation = true
            let id = preview.beginWindow()
            recognitionRequest = request
            recognitionTask = speech.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal == true
                let failure = error as NSError?
                let silence = failure?.domain == "kAFAssistantErrorDomain" && failure?.code == 1110
                let failed = failure != nil
                Task { @MainActor [weak self] in
                    guard let self, preview.accepts(id), let writer else { return }
                    if let text { preview.receive(text, from: id) }
                    if failed && !silence {
                        closeWindow()
                        preview.suspend(.unavailable)
                    } else if final || silence {
                        openWindow(writer)
                    }
                }
            }
            Self.attach(request, to: source)
            // Renew only the speech request. The AAC file spans every window.
            windowTimer = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                guard let self, preview.accepts(id), let writer else { return }
                openWindow(writer)
            }
        }

        // The tap calls this closure off the main actor. Only the writer can
        // append to the request, and teardown detaches it before endAudio().
        nonisolated private static func attach(_ request: SFSpeechAudioBufferRecognitionRequest, to source: VoicePCMWriter) {
            source.setSpeechInput { pcm in request.append(pcm) }
        }

        func stopRealtimeTranscription(for source: VoicePCMWriter, pausing: Bool = false) {
            guard writer === source else { return }
            closeWindow()
            writer = nil
            if pausing { preview.suspend() }
            else { preview = VoicePreview() }
        }

        private func closeWindow() {
            windowTimer?.cancel()
            windowTimer = nil
            writer?.setSpeechInput(nil)
            recognitionRequest?.endAudio()
            recognitionTask?.cancel()
            recognitionRequest = nil
            recognitionTask = nil
            recognizer = nil
        }

        private func localeForLanguageCode(_ languageCode: String) -> Locale {
            // Convert language code to appropriate locale
            switch languageCode.lowercased() {
            case "ko", "korean":
                Locale(identifier: "ko-KR")
            case "en", "english":
                Locale(identifier: "en-US")
            case "ja", "japanese":
                Locale(identifier: "ja-JP")
            case "zh", "chinese":
                Locale(identifier: "zh-CN")
            case "es", "spanish":
                Locale(identifier: "es-ES")
            case "fr", "french":
                Locale(identifier: "fr-FR")
            case "de", "german":
                Locale(identifier: "de-DE")
            case "ru", "russian":
                Locale(identifier: "ru-RU")
            default:
                Locale(identifier: languageCode)
            }
        }

        public func getLastDetectedLanguage() -> String? {
            detectedLanguage
        }
    }

    /// Files imported or retranscribed in the editor use the same local recognizer.
    public struct OnDeviceTranscriptionService: ITranscriptionService {
        public init() {}
        public var isTranscribing: Bool { false }
        public var transcriptionProgress: Double { 0 }
        public func transcribeAudioFile(at url: URL, language: String?) async throws -> String {
            try await SpeechRecognitionService.shared.transcribeAudioFile(at: url, language: language).text
        }
    }

    // MARK: - Error Types

    public enum SpeechRecognitionError: LocalizedError {
        case notAuthorized
        case recognizerNotAvailable
        case requestCreationFailed
        case audioSessionError
        case timeout

        public var errorDescription: String? {
            switch self {
            case .notAuthorized:
                "Speech recognition not authorized"
            case .recognizerNotAvailable:
                "Speech recognizer not available"
            case .requestCreationFailed:
                "Failed to create recognition request"
            case .audioSessionError:
                "Audio session configuration failed"
            case .timeout:
                "Transcription timed out. Please try again."
            }
        }
    }
#endif // os(iOS)
