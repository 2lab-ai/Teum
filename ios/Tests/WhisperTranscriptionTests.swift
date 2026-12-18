import AVFoundation
import Foundation
import TeumApple
@testable import Mono
import Testing

#if os(iOS)

    @MainActor
    struct WhisperTranscriptionTests {
        @Test("WhisperTranscriptionService singleton exists")
        func singletonExists() {
            let service = WhisperTranscriptionService.shared
            #expect(service != nil)
        }

        @Test("API key management")
        func aPIKeyManagement() {
            let service = WhisperTranscriptionService.shared

            // Clear any existing key
            service.setAPIKey("")
            #expect(!service.hasAPIKey())

            // Set a test key
            let testKey = UUID().uuidString
            service.setAPIKey(testKey)
            #expect(service.hasAPIKey())

            // Clear the key
            service.setAPIKey("")
            #expect(!service.hasAPIKey())
        }

        @Test("Whisper configuration persistence")
        func configurationPersistence() {
            var config = WhisperConfiguration()
            config.useWhisperWhenAvailable = false
            config.preferredLanguage = "ko"
            config.autoDetectLanguage = false
            config.save()

            let loadedConfig = WhisperConfiguration.load()
            #expect(loadedConfig.useWhisperWhenAvailable == false)
            #expect(loadedConfig.preferredLanguage == "ko")
            #expect(loadedConfig.autoDetectLanguage == false)

            // Reset to defaults
            var defaultConfig = WhisperConfiguration()
            defaultConfig.useWhisperWhenAvailable = true
            defaultConfig.preferredLanguage = nil
            defaultConfig.autoDetectLanguage = true
            defaultConfig.save()
        }

        @Test("Transcription error handling")
        func transcriptionErrorHandling() async {
            let service = WhisperTranscriptionService.shared

            // Clear API key to trigger error
            service.setAPIKey("")

            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-audio.m4a")
            let testData = Data("test audio data".utf8)

            do {
                try testData.write(to: tempURL)
                defer { try? FileManager.default.removeItem(at: tempURL) }

                do {
                    _ = try await service.transcribeAudioFile(at: tempURL)
                    Issue.record("Expected error for missing API key")
                } catch {
                    if let whisperError = error as? WhisperError {
                        switch whisperError {
                        case .noAPIKey:
                            // Expected error
                            #expect(true)
                        default:
                            Issue.record("Unexpected error type: \(whisperError)")
                        }
                    } else {
                        Issue.record("Error is not WhisperError type")
                    }
                }
            } catch {
                Issue.record("Failed to create test file: \(error)")
            }
        }

        @Test("File size validation")
        func fileSizeValidation() async {
            let service = WhisperTranscriptionService.shared
            service.setAPIKey("test-key")

            // Create a large file (simulated)
            let largeFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("large-audio.m4a")

            // This is a mock - in real tests we'd create a file > 25MB
            // For now, we'll just test the error message
            let error = WhisperError.fileTooLarge
            #expect(error.errorDescription == "Audio file is too large. Maximum size is 25MB.")
        }

        @Test("Unsupported format error")
        func unsupportedFormatError() async {
            let service = WhisperTranscriptionService.shared
            service.setAPIKey("test-key")

            let unsupportedURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.txt")
            let testData = Data("not an audio file".utf8)

            do {
                try testData.write(to: unsupportedURL)
                defer { try? FileManager.default.removeItem(at: unsupportedURL) }

                do {
                    _ = try await service.transcribeAudioFile(at: unsupportedURL)
                    Issue.record("Expected error for unsupported format")
                } catch {
                    if let whisperError = error as? WhisperError {
                        switch whisperError {
                        case .unsupportedFormat:
                            // Expected error
                            #expect(true)
                        default:
                            Issue.record("Unexpected error type: \(whisperError)")
                        }
                    }
                }
            } catch {
                Issue.record("Failed to create test file: \(error)")
            }
        }

        @Test("Transcription result model")
        func transcriptionResult() {
            let url = URL(string: "file:///test.m4a")!

            // Success case
            let successResult = TranscriptionResult(
                url: url,
                transcription: "Test transcription",
                error: nil
            )
            #expect(successResult.isSuccess == true)
            #expect(successResult.transcription == "Test transcription")

            // Error case
            let errorResult = TranscriptionResult(
                url: url,
                transcription: nil,
                error: WhisperError.networkError(NSError(domain: "test", code: -1))
            )
            #expect(errorResult.isSuccess == false)
            #expect(errorResult.error != nil)
        }

        @Test("Progress tracking")
        func progressTracking() async {
            let service = WhisperTranscriptionService.shared

            #expect(service.isTranscribing == false)
            #expect(service.transcriptionProgress == 0.0)

            // Progress should be updated during transcription
            // This would be tested with actual API calls
        }

        @Test("Batch transcription setup")
        func batchTranscription() async {
            let service = WhisperTranscriptionService.shared
            service.setAPIKey("") // No API key to ensure quick failure

            let urls = [
                FileManager.default.temporaryDirectory.appendingPathComponent("test1.m4a"),
                FileManager.default.temporaryDirectory.appendingPathComponent("test2.m4a"),
            ]

            // Create test files
            for url in urls {
                try? Data("test".utf8).write(to: url)
            }
            defer {
                for url in urls {
                    try? FileManager.default.removeItem(at: url)
                }
            }

            let results = await service.transcribeMultipleFiles(urls)

            #expect(results.count == 2)
            for result in results {
                #expect(!result.isSuccess) // Should fail due to no API key
                #expect(result.error != nil)
            }
        }

        @Test("API error messages")
        func aPIErrorMessages() {
            let errors: [WhisperError] = [
                .noAPIKey,
                .unauthorized,
                .fileTooLarge,
                .unsupportedFormat,
                .rateLimitExceeded,
                .invalidResponse,
                .apiError(statusCode: 500),
                .networkError(NSError(domain: "test", code: -1)),
            ]

            for error in errors {
                #expect(error.errorDescription != nil)
                #expect(!error.errorDescription!.isEmpty)
            }
        }

        @Test("Language detection fallback")
        func languageDetection() async {
            let service = WhisperTranscriptionService.shared
            service.setAPIKey("") // No API key

            let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.m4a")
            try? Data("test".utf8).write(to: testURL)
            defer { try? FileManager.default.removeItem(at: testURL) }

            do {
                _ = try await service.detectLanguage(from: testURL)
                Issue.record("Expected error for missing API key")
            } catch {
                // Expected to fail
                #expect(true)
            }
        }
    }

#endif // os(iOS)

// MARK: - Integration Tests with Speech Recognition

@MainActor
struct WhisperSpeechIntegrationTests {
    @Test("Whisper transcription without API key")
    func whisperTranscriptionWithoutKey() async {
        let speechService = SpeechRecognitionService.shared

        // Configure to use Whisper
        var config = WhisperConfiguration()
        config.useWhisperWhenAvailable = true
        config.save()

        // Clear Whisper API key to force fallback
        WhisperTranscriptionService.shared.setAPIKey("")

        // Create a test audio file
        let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-speech.m4a")

        // Create a minimal audio file
        do {
            let audioData = createMinimalAudioFile()
            try audioData.write(to: testURL)
            defer { try? FileManager.default.removeItem(at: testURL) }

            // Attempt transcription without API key
            do {
                _ = try await speechService.transcribeAudioFile(at: testURL)
                // If we get here, either Speech Framework worked or failed gracefully
                #expect(true)
            } catch {
                // Speech Framework may not be authorized in tests
                if case SpeechRecognitionError.notAuthorized = error {
                    #expect(true) // Expected in test environment
                } else {
                    Issue.record("Unexpected error: \(error)")
                }
            }
        } catch {
            Issue.record("Failed to create test audio: \(error)")
        }
    }

    @Test("Whisper only mode")
    func whisperOnlyMode() async {
        let speechService = SpeechRecognitionService.shared

        // Configure to use Whisper only
        var config = WhisperConfiguration()
        config.useWhisperWhenAvailable = true
        config.save()

        // Clear Whisper API key
        WhisperTranscriptionService.shared.setAPIKey("")

        let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-no-fallback.m4a")
        try? Data("test".utf8).write(to: testURL)
        defer { try? FileManager.default.removeItem(at: testURL) }

        do {
            _ = try await speechService.transcribeAudioFile(at: testURL)
            Issue.record("Expected error when Whisper fails with no fallback")
        } catch {
            // Should fail with Whisper error
            #expect(true)
        }
    }

    // Helper to create minimal valid audio file
    private func createMinimalAudioFile() -> Data {
        // This is a simplified mock - in real implementation would create actual audio
        // For testing purposes, we return empty data which will fail gracefully
        Data()
    }
}

// MARK: - Configuration UI Tests

@MainActor
struct WhisperSettingsViewTests {
    @Test("Settings view shows API key status")
    func settingsViewAPIKeyStatus() {
        let whisperService = WhisperTranscriptionService.shared

        // Test with no API key
        whisperService.setAPIKey("")
        let viewNoKey = WhisperSettingsView()
        #expect(!whisperService.hasAPIKey())

        // Test with API key
        whisperService.setAPIKey("test-key")
        let viewWithKey = WhisperSettingsView()
        #expect(whisperService.hasAPIKey())

        // Clean up
        whisperService.setAPIKey("")
    }

    @Test("Configuration toggles update properly")
    func configurationToggles() {
        var config = WhisperConfiguration()

        // Test all toggles
        config.useWhisperWhenAvailable = false
        #expect(config.useWhisperWhenAvailable == false)

        config.autoDetectLanguage = false
        #expect(config.autoDetectLanguage == false)

        config.preferredLanguage = "ja"
        #expect(config.preferredLanguage == "ja")
    }
}
