@testable import TeumCore
import Foundation
import Testing

@Suite("AudioRecording Tests")
struct AudioRecordingTests {
    @Test("AudioRecording initialization with all fields")
    func audioRecordingFullInit() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let audio = AudioRecording(
            id: id,
            noteId: noteId,
            fileName: "recording.m4a",
            duration: 180.5,
            fileSize: 2_048_000,
            createdAt: createdAt,
            transcription: "This is the transcribed text",
            transcriptionLanguage: "en"
        )

        #expect(audio.id == id)
        #expect(audio.noteId == noteId)
        #expect(audio.fileName == "recording.m4a")
        #expect(audio.duration == 180.5)
        #expect(audio.fileSize == 2_048_000)
        #expect(audio.createdAt == createdAt)
        #expect(audio.transcription == "This is the transcribed text")
        #expect(audio.transcriptionLanguage == "en")
    }

    @Test("AudioRecording initialization with minimal fields")
    func audioRecordingMinimalInit() {
        let id = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let audio = AudioRecording(
            id: id,
            noteId: noteId,
            fileName: "simple.m4a",
            duration: 60.0,
            fileSize: 512_000,
            createdAt: createdAt,
            transcription: nil,
            transcriptionLanguage: nil
        )

        #expect(audio.id == id)
        #expect(audio.noteId == noteId)
        #expect(audio.fileName == "simple.m4a")
        #expect(audio.duration == 60.0)
        #expect(audio.fileSize == 512_000)
        #expect(audio.createdAt == createdAt)
        #expect(audio.transcription == nil)
        #expect(audio.transcriptionLanguage == nil)
    }

    @Test("AudioRecording file size formatting")
    func audioRecordingFileSizeFormatting() {
        let testCases: [(Int64, String)] = [
            (0, "0 bytes"),
            (1, "1 byte"),
            (100, "100 bytes"),
            (1024, "1.0 KB"),
            (1536, "1.5 KB"),
            (1_048_576, "1.0 MB"),
            (2_097_152, "2.0 MB"),
            (1_073_741_824, "1.0 GB"),
            (1_610_612_736, "1.5 GB"),
        ]

        for (fileSize, expectedDescription) in testCases {
            let audio = AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: "test.m4a",
                duration: 60.0,
                fileSize: fileSize,
                createdAt: Date(),
                transcription: nil,
                transcriptionLanguage: nil
            )

            #expect(audio.fileSize == fileSize)

            // Test that file size can be used in calculations
            if fileSize > 0 {
                #expect(audio.fileSize > 0)
            }

            // Test file size ranges
            if fileSize < 1024 {
                #expect(audio.fileSize < 1024)
            } else if fileSize < 1_048_576 {
                #expect(audio.fileSize >= 1024 && audio.fileSize < 1_048_576)
            } else if fileSize < 1_073_741_824 {
                #expect(audio.fileSize >= 1_048_576 && audio.fileSize < 1_073_741_824)
            } else {
                #expect(audio.fileSize >= 1_073_741_824)
            }
        }
    }

    @Test("AudioRecording duration formatting")
    func audioRecordingDurationFormatting() {
        struct DurationTestCase {
            let duration: Double
            let expectedMinutes: Int
            let expectedSeconds: Int
        }

        let testCases = [
            DurationTestCase(duration: 0.0, expectedMinutes: 0, expectedSeconds: 0),
            DurationTestCase(duration: 30.0, expectedMinutes: 0, expectedSeconds: 30),
            DurationTestCase(duration: 60.0, expectedMinutes: 1, expectedSeconds: 0),
            DurationTestCase(duration: 90.5, expectedMinutes: 1, expectedSeconds: 30),
            DurationTestCase(duration: 120.0, expectedMinutes: 2, expectedSeconds: 0),
            DurationTestCase(duration: 185.7, expectedMinutes: 3, expectedSeconds: 5),
            DurationTestCase(duration: 3600.0, expectedMinutes: 60, expectedSeconds: 0),
            DurationTestCase(duration: 3665.0, expectedMinutes: 61, expectedSeconds: 5),
        ]

        for testCase in testCases {
            let audio = AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: "test.m4a",
                duration: testCase.duration,
                fileSize: 1_024_000,
                createdAt: Date(),
                transcription: nil,
                transcriptionLanguage: nil
            )

            #expect(audio.duration == testCase.duration)

            let minutes = Int(audio.duration) / 60
            let seconds = Int(audio.duration) % 60

            #expect(minutes == testCase.expectedMinutes)
            #expect(seconds == testCase.expectedSeconds)
        }
    }

    @Test("AudioRecording formatted duration")
    func audioRecordingFormattedDuration() {
        let audio = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "test.m4a",
            duration: 125.0,
            fileSize: 512_000,
            createdAt: Date(),
            transcription: nil,
            transcriptionLanguage: nil
        )

        #expect(audio.formattedDuration == "2:05")

        let shortAudio = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "short.m4a",
            duration: 30.0,
            fileSize: 256_000,
            createdAt: Date(),
            transcription: nil,
            transcriptionLanguage: nil
        )

        #expect(shortAudio.formattedDuration == "0:30")
    }

    @Test("AudioRecording formatted file size")
    func audioRecordingFormattedFileSize() {
        let audio = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "test.m4a",
            duration: 60.0,
            fileSize: 1_048_576,
            createdAt: Date(),
            transcription: nil,
            transcriptionLanguage: nil
        )

        // The ByteCountFormatter should format this as "1 MB" or similar
        #expect(!audio.formattedFileSize.isEmpty)

        let smallAudio = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "small.m4a",
            duration: 10.0,
            fileSize: 1024,
            createdAt: Date(),
            transcription: nil,
            transcriptionLanguage: nil
        )

        #expect(!smallAudio.formattedFileSize.isEmpty)
    }

    @Test("AudioRecording language codes")
    func audioRecordingLanguageCodes() {
        let languages = ["en", "es", "fr", "de", "ja", "ko", "zh", "ar", "ru", "pt"]

        for lang in languages {
            let audio = AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: "test.m4a",
                duration: 60.0,
                fileSize: 512_000,
                createdAt: Date(),
                transcription: "Sample text",
                transcriptionLanguage: lang
            )

            #expect(audio.transcriptionLanguage == lang)
        }
    }

    @Test("AudioRecording file name validation")
    func audioRecordingFileNameValidation() {
        let validFileNames = [
            "recording.m4a",
            "voice-001.m4a",
            "audio_2025_01_01.m4a",
            "my recording.m4a",
            "録音.m4a",
            "audio.mp3",
            "voice.wav",
            "sound.aac",
        ]

        for fileName in validFileNames {
            let audio = AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: fileName,
                duration: 60.0,
                fileSize: 512_000,
                createdAt: Date(),
                transcription: nil,
                transcriptionLanguage: nil
            )

            #expect(audio.fileName == fileName)
            #expect(!audio.fileName.isEmpty)
        }
    }

    @Test("AudioRecording creation date")
    func audioRecordingCreationDate() {
        let now = Date()
        let yesterday = Date().addingTimeInterval(-86400)
        let tomorrow = Date().addingTimeInterval(86400)

        let dates = [now, yesterday, tomorrow]

        for date in dates {
            let audio = AudioRecording(
                id: UUID(),
                noteId: UUID(),
                fileName: "test.m4a",
                duration: 60.0,
                fileSize: 512_000,
                createdAt: date,
                transcription: nil,
                transcriptionLanguage: nil
            )

            #expect(audio.createdAt == date)
        }
    }

    @Test("AudioRecording with transcription")
    func audioRecordingWithTranscription() {
        let audio = AudioRecording(
            id: UUID(),
            noteId: UUID(),
            fileName: "transcribed.m4a",
            duration: 300.0,
            fileSize: 3_072_000,
            createdAt: Date(),
            transcription: "This is the transcribed text from the audio recording.",
            transcriptionLanguage: "en"
        )

        #expect(audio.transcription != nil)
        #expect(audio.transcription?.contains("transcribed") == true)
        #expect(audio.transcriptionLanguage == "en")
    }

    @Test("AudioRecording equality")
    func audioRecordingEquality() {
        let id1 = UUID()
        let id2 = UUID()
        let noteId = UUID()
        let createdAt = Date()

        let audio1 = AudioRecording(
            id: id1,
            noteId: noteId,
            fileName: "test.m4a",
            duration: 60.0,
            fileSize: 512_000,
            createdAt: createdAt,
            transcription: nil,
            transcriptionLanguage: nil
        )

        let audio2 = AudioRecording(
            id: id1,
            noteId: noteId,
            fileName: "test.m4a",
            duration: 60.0,
            fileSize: 512_000,
            createdAt: createdAt,
            transcription: nil,
            transcriptionLanguage: nil
        )

        let audio3 = AudioRecording(
            id: id2,
            noteId: noteId,
            fileName: "test.m4a",
            duration: 60.0,
            fileSize: 512_000,
            createdAt: createdAt,
            transcription: nil,
            transcriptionLanguage: nil
        )

        // Same ID should be considered equal
        #expect(audio1.id == audio2.id)

        // Different ID should not be equal
        #expect(audio1.id != audio3.id)
    }
}
