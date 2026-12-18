#if os(iOS)
    import AVFoundation
    import Foundation
    import Speech
    import TeumCore

    @MainActor
    public class SpeechRecognitionService: NSObject, ObservableObject {
        public static let shared = SpeechRecognitionService()

        private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
        private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
        private var recognitionTask: SFSpeechRecognitionTask?
        private let audioEngine = AVAudioEngine()
        private var detectedLanguage: String?

        @Published public var transcribedText: String = ""
        @Published public var isTranscribing: Bool = false
        @Published public var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined

        override public init() {
            super.init()
            speechRecognizer?.delegate = self
        }

        public func requestAuthorization() async -> Bool {
            await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { authStatus in
                    Task { @MainActor in
                        self.authorizationStatus = authStatus
                        continuation.resume(returning: authStatus == .authorized)
                    }
                }
            }
        }

        public func transcribeAudioFile(at url: URL, language: String? = nil) async throws -> (text: String, detectedLanguage: String?) {
            guard url.isFileURL else { throw SpeechRecognitionError.requestCreationFailed }
            let locale = language.map(localeForLanguageCode) ?? Locale.current
            guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
                throw SpeechRecognitionError.recognizerNotAvailable
            }
            authorizationStatus = SFSpeechRecognizer.authorizationStatus()
            if authorizationStatus != .authorized {
                guard await requestAuthorization() else { throw SpeechRecognitionError.notAuthorized }
            }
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
                    for try await segment in stream where !segment.isEmpty { parts.append(segment) }
                } catch let error as NSError where error.domain == "kAFAssistantErrorDomain" && error.code == 1110 {
                    // No speech in this window. Continue with the next one.
                    continue
                }
            }
            try Task.checkCancellation()
            guard !parts.isEmpty else { throw SpeechRecognitionError.requestCreationFailed }
            return parts.joined(separator: " ")
        }

        // swiftlint:disable:next function_body_length
        public func startRealtimeTranscription() throws {
            if authorizationStatus != .authorized {
                throw SpeechRecognitionError.notAuthorized
            }

            guard let recognizer = speechRecognizer, recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                throw SpeechRecognitionError.recognizerNotAvailable
            }

            // Cancel previous task if any
            stopRealtimeTranscription()

            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            recognitionRequest = SFSpeechAudioBufferRecognitionRequest()

            guard let recognitionRequest else {
                throw SpeechRecognitionError.requestCreationFailed
            }

            recognitionRequest.shouldReportPartialResults = true
            recognitionRequest.requiresOnDeviceRecognition = true

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
                self.recognitionRequest?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()

            isTranscribing = true
            transcribedText = ""

            recognitionTask = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
                guard let self else { return }

                if let result {
                    #if os(iOS)
                        if #available(iOS 15, *) {
                            Task { @MainActor in
                                self.transcribedText = result.bestTranscription.formattedString
                            }
                        } else {
                            DispatchQueue.main.async {
                                self.transcribedText = result.bestTranscription.formattedString
                            }
                        }
                    #else
                        DispatchQueue.main.async {
                            self.transcribedText = result.bestTranscription.formattedString
                        }
                    #endif
                }

                if error != nil || result?.isFinal == true {
                    #if os(iOS)
                        if #available(iOS 15, *) {
                            Task { @MainActor in
                                self.stopRealtimeTranscription()
                            }
                        } else {
                            DispatchQueue.main.async {
                                self.stopRealtimeTranscription()
                            }
                        }
                    #else
                        DispatchQueue.main.async {
                            self.stopRealtimeTranscription()
                        }
                    #endif
                }
            }
        }

        public func stopRealtimeTranscription() {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
            recognitionRequest?.endAudio()
            recognitionTask?.cancel()
            recognitionRequest = nil
            recognitionTask = nil
            #if os(iOS)
                if #available(iOS 13, *) {
                    isTranscribing = false
                }
            #endif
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

    // MARK: - SFSpeechRecognizerDelegate

    extension SpeechRecognitionService: SFSpeechRecognizerDelegate {
        public nonisolated func speechRecognizer(_: SFSpeechRecognizer, availabilityDidChange available: Bool) {
            #if os(iOS)
                if #available(iOS 15, *) {
                    Task { @MainActor in
                        if !available {
                            stopRealtimeTranscription()
                        }
                    }
                } else {
                    DispatchQueue.main.async {
                        if !available {
                            self.stopRealtimeTranscription()
                        }
                    }
                }
            #else
                DispatchQueue.main.async {
                    if !available {
                        self.stopRealtimeTranscription()
                    }
                }
            #endif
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
