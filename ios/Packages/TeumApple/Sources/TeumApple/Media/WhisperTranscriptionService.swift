// swiftlint:disable file_length
#if os(iOS) && !EXTENSION
    import AVFoundation
    import Foundation

    // MARK: - Whisper API Service

    @MainActor
    public class WhisperTranscriptionService: NSObject, ObservableObject {
        public static let shared = WhisperTranscriptionService()

        // MARK: - Published Properties

        @Published public var isTranscribing = false
        @Published public var transcriptionProgress: Double = 0.0
        @Published public var lastError: WhisperError?

        // MARK: - Configuration

        private let apiEndpoint = "https://api.openai.com/v1/audio/transcriptions"
        private let maxFileSize: Int64 = 25 * 1024 * 1024 // 25MB limit for Whisper API
        private let supportedFormats = ["m4a", "mp3", "mp4", "mpeg", "mpga", "wav", "webm"]
        private var lastDetectedLanguage: String?

        private var apiKey: String? {
            get {
                UserDefaults.standard.string(forKey: "whisperAPIKey")
            }
            set {
                if let key = newValue {
                    UserDefaults.standard.set(key, forKey: "whisperAPIKey")
                    saveAPIKeyToKeychain(key)
                } else {
                    UserDefaults.standard.removeObject(forKey: "whisperAPIKey")
                    deleteAPIKeyFromKeychain()
                }
            }
        }

        // MARK: - Initialization

        override init() {
            super.init()
            loadAPIKeyFromKeychain()
        }

        // MARK: - API Key Management

        public func setAPIKey(_ key: String) {
            apiKey = key
        }

        public func hasAPIKey() -> Bool {
            guard let key = apiKey else { return false }
            return !key.isEmpty
        }

        public func validateAPIKey() async -> Bool {
            guard let key = apiKey else { return false }

            // Use a simple API request to validate the key
            var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.httpMethod = "GET"
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let httpResponse = response as? HTTPURLResponse {
                    switch httpResponse.statusCode {
                    case 200: return true
                    case 401: return false
                    default:
                        // Consider other status codes as network issues, not auth issues
                        return true
                    }
                }
                return false
            } catch {
                // Network error, not auth error
                return true
            }
        }

        // MARK: - Transcription Methods

        // swiftlint:disable:next function_body_length
        public func transcribeAudioFile(at url: URL, language: String? = nil) async throws -> String {
            guard let apiKey, !apiKey.isEmpty else {
                throw WhisperError.noAPIKey
            }

            // Check file exists
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw WhisperError.fileNotFound
            }

            // Check file size
            let fileAttributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let fileSize = fileAttributes[.size] as? Int64 ?? 0

            if fileSize == 0 {
                throw WhisperError.emptyFile
            }

            if fileSize > maxFileSize {
                throw WhisperError.fileTooLarge
            }

            // Check file format
            let fileExtension = url.pathExtension.lowercased()
            guard supportedFormats.contains(fileExtension) else {
                throw WhisperError.unsupportedFormat
            }

            isTranscribing = true
            transcriptionProgress = 0.0

            // Prepare multipart form data
            let boundary = UUID().uuidString
            var request = URLRequest(url: URL(string: apiEndpoint)!)
            request.httpMethod = "POST"
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

            var body = Data()

            // Add model parameter
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"model\"\r\n\r\n".utf8))
            body.append(Data("whisper-1\r\n".utf8))

            // Add language parameter if specified
            if let language {
                body.append(Data("--\(boundary)\r\n".utf8))
                body.append(Data("Content-Disposition: form-data; name=\"language\"\r\n\r\n".utf8))
                body.append(Data("\(language)\r\n".utf8))
            }

            // Add response format - use verbose_json to get language detection
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"response_format\"\r\n\r\n".utf8))
            body.append(Data("verbose_json\r\n".utf8))

            // Add file header to body
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data(
                "Content-Disposition: form-data; name=\"file\"; filename=\"\(url.lastPathComponent)\"\r\n".utf8
            ))
            body.append(Data("Content-Type: audio/\(fileExtension)\r\n\r\n".utf8))

            // Stream audio file data to avoid loading entire file into memory
            guard let fileHandle = try? FileHandle(forReadingFrom: url) else {
                isTranscribing = false
                throw WhisperError.fileReadError
            }

            defer { fileHandle.closeFile() }

            // Read file in chunks
            let chunkSize = 1024 * 1024 // 1MB chunks
            while autoreleasepool(invoking: {
                let chunk = fileHandle.readData(ofLength: chunkSize)
                if !chunk.isEmpty {
                    body.append(chunk)
                    return true
                }
                return false
            }) {}

            body.append(Data("\r\n".utf8))

            // End boundary
            body.append(Data("--\(boundary)--\r\n".utf8))

            request.httpBody = body

            // Create session with timeout
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 60.0 // 60 second timeout
            config.timeoutIntervalForResource = 300.0 // 5 minute resource timeout

            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)

            do {
                let (data, response) = try await session.data(for: request)

                // Clean up state
                await MainActor.run {
                    isTranscribing = false
                    transcriptionProgress = 1.0
                }

                guard let httpResponse = response as? HTTPURLResponse else {
                    throw WhisperError.invalidResponse
                }

                switch httpResponse.statusCode {
                case 200:
                    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let text = json["text"] as? String
                    else {
                        throw WhisperError.invalidResponse
                    }

                    // Store detected language if available (from verbose_json response)
                    if let detectedLanguage = json["language"] as? String {
                        lastDetectedLanguage = detectedLanguage
                    } else {
                        lastDetectedLanguage = nil
                    }

                    return text

                case 401: throw WhisperError.unauthorized

                case 413: throw WhisperError.fileTooLarge

                case 429: throw WhisperError.rateLimitExceeded

                default: throw WhisperError.apiError(statusCode: httpResponse.statusCode)
                }
            } catch let error as WhisperError {
                await MainActor.run {
                    isTranscribing = false
                    lastError = error
                }
                throw error
            } catch {
                let whisperError = WhisperError.networkError(error)
                await MainActor.run {
                    isTranscribing = false
                    lastError = whisperError
                }
                throw whisperError
            }
        }

        // MARK: - Batch Transcription

        public func transcribeMultipleFiles(_ urls: [URL], language: String? = nil) async -> [TranscriptionResult] {
            var results: [TranscriptionResult] = []

            for (index, url) in urls.enumerated() {
                let progress = Double(index) / Double(urls.count)
                await MainActor.run {
                    transcriptionProgress = progress
                }

                do {
                    let transcription = try await transcribeAudioFile(at: url, language: language)
                    results.append(TranscriptionResult(
                        url: url,
                        transcription: transcription,
                        detectedLanguage: lastDetectedLanguage,
                        error: nil
                    ))
                } catch {
                    results.append(TranscriptionResult(
                        url: url,
                        transcription: nil,
                        detectedLanguage: nil,
                        error: error
                    ))
                }
            }

            return results
        }

        // MARK: - Language Detection

        public func detectLanguage(from audioURL: URL) async throws -> String {
            // Whisper API will auto-detect language if not specified
            // We can parse the response to get the detected language
            _ = try await transcribeAudioFile(at: audioURL, language: nil)

            // Return the detected language from the last transcription
            if let detectedLanguage = lastDetectedLanguage {
                return detectedLanguage
            }

            // Fallback to current locale
            if #available(iOS 16.0, *) {
                return Locale.current.language.languageCode?.identifier ?? "en"
            } else {
                return Locale.current.languageCode ?? "en"
            }
        }

        // MARK: - Get Last Detected Language

        public func getLastDetectedLanguage() -> String? {
            lastDetectedLanguage
        }

        // MARK: - Keychain Management

        private func saveAPIKeyToKeychain(_ key: String) {
            let data = Data(key.utf8)
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: "WhisperAPIKey",
                kSecValueData as String: data,
            ]

            SecItemDelete(query as CFDictionary)
            SecItemAdd(query as CFDictionary, nil)
        }

        private func loadAPIKeyFromKeychain() {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: "WhisperAPIKey",
                kSecReturnData as String: true,
            ]

            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)

            if status == errSecSuccess,
               let data = result as? Data,
               let key = String(data: data, encoding: .utf8)
            {
                apiKey = key
            }
        }

        private func deleteAPIKeyFromKeychain() {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: "WhisperAPIKey",
            ]

            SecItemDelete(query as CFDictionary)
        }
    }

    // MARK: - URLSessionTaskDelegate

    extension WhisperTranscriptionService: URLSessionTaskDelegate {
        public nonisolated func urlSession(
            _: URLSession,
            task _: URLSessionTask,
            didSendBodyData _: Int64,
            totalBytesSent: Int64,
            totalBytesExpectedToSend: Int64
        ) {
            let progress = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
            Task { @MainActor in
                self.transcriptionProgress = progress * 0.5 // Upload is 50% of total progress
            }
        }
    }

    // MARK: - Error Types

    public enum WhisperError: LocalizedError {
        case noAPIKey
        case unauthorized
        case fileTooLarge
        case unsupportedFormat
        case rateLimitExceeded
        case invalidResponse
        case apiError(statusCode: Int)
        case networkError(Error)
        case fileNotFound
        case emptyFile
        case fileReadError

        public var errorDescription: String? {
            switch self {
            case .noAPIKey:
                "No API key configured. Please add your OpenAI API key in Settings."
            case .unauthorized:
                "Invalid API key. Please check your OpenAI API key."
            case .fileTooLarge:
                "Audio file is too large. Maximum size is 25MB."
            case .unsupportedFormat:
                "Unsupported audio format. Supported formats: m4a, mp3, mp4, wav, webm."
            case .rateLimitExceeded:
                "API rate limit exceeded. Please try again later."
            case .invalidResponse:
                "Invalid response from server. Please try again."
            case let .apiError(statusCode):
                "API error (status code: \(statusCode)). Please try again."
            case let .networkError(error):
                "Network error: \(error.localizedDescription)"
            case .fileNotFound:
                "Audio file not found."
            case .emptyFile:
                "Audio file is empty."
            case .fileReadError:
                "Failed to read audio file."
            }
        }
    }

    // MARK: - Transcription Result

    public struct TranscriptionResult {
        public let url: URL
        public let transcription: String?
        public let detectedLanguage: String?
        public let error: Error?

        public init(
            url: URL,
            transcription: String?,
            detectedLanguage: String? = nil,
            error: Error?
        ) {
            self.url = url
            self.transcription = transcription
            self.detectedLanguage = detectedLanguage
            self.error = error
        }

        public var isSuccess: Bool {
            transcription != nil && error == nil
        }

        public var languageDisplay: String {
            guard let language = detectedLanguage else { return "" }
            switch language {
            case "ko", "korean":
                return "🇰🇷 한국어"
            case "en", "english":
                return "🇺🇸 English"
            case "ja", "japanese":
                return "🇯🇵 日本語"
            case "zh", "chinese":
                return "🇨🇳 中文"
            case "es", "spanish":
                return "🇪🇸 Español"
            case "fr", "french":
                return "🇫🇷 Français"
            case "de", "german":
                return "🇩🇪 Deutsch"
            case "ru", "russian":
                return "🇷🇺 Русский"
            default:
                return language.capitalized
            }
        }
    }

    // MARK: - Whisper Configuration

    public struct WhisperConfiguration {
        public var useWhisperWhenAvailable: Bool = true
        public var preferredLanguage: String?
        public var autoDetectLanguage: Bool = true

        public init(
            useWhisperWhenAvailable: Bool = true,
            preferredLanguage: String? = nil,
            autoDetectLanguage: Bool = true
        ) {
            self.useWhisperWhenAvailable = useWhisperWhenAvailable
            self.preferredLanguage = preferredLanguage
            self.autoDetectLanguage = autoDetectLanguage
        }

        public static func load() -> WhisperConfiguration {
            let defaults = UserDefaults.standard
            return WhisperConfiguration(
                useWhisperWhenAvailable: defaults.bool(forKey: "whisperUseWhenAvailable"),
                preferredLanguage: defaults.string(forKey: "whisperPreferredLanguage"),
                autoDetectLanguage: defaults.bool(forKey: "whisperAutoDetectLanguage")
            )
        }

        public func save() {
            let defaults = UserDefaults.standard
            defaults.set(useWhisperWhenAvailable, forKey: "whisperUseWhenAvailable")
            defaults.set(preferredLanguage, forKey: "whisperPreferredLanguage")
            defaults.set(autoDetectLanguage, forKey: "whisperAutoDetectLanguage")
            // Clean up legacy key
            defaults.removeObject(forKey: "whisperFallbackToSpeech")
        }
    }

#endif // os(iOS) && !EXTENSION
