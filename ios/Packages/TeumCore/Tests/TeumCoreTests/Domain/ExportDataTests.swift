@testable import TeumCore
import Foundation
import Testing

@Suite("ExportData Tests")
struct ExportDataTests {
    @Test("ExportStatistics initialization and properties")
    func exportStatistics() {
        let firstDate = Date()
        let lastDate = Date().addingTimeInterval(86400)

        let stats = ExportStatistics(
            totalNotes: 100,
            totalCharacters: 5000,
            averageLength: 50,
            longestStreak: 10,
            mostProductiveWeekday: "Monday",
            firstNoteDate: firstDate,
            lastNoteDate: lastDate
        )

        #expect(stats.totalNotes == 100)
        #expect(stats.totalCharacters == 5000)
        #expect(stats.averageLength == 50)
        #expect(stats.longestStreak == 10)
        #expect(stats.mostProductiveWeekday == "Monday")
        #expect(stats.firstNoteDate == firstDate)
        #expect(stats.lastNoteDate == lastDate)
    }

    @Test("ExportStatistics Codable")
    func exportStatisticsCodable() throws {
        let stats = ExportStatistics(
            totalNotes: 50,
            totalCharacters: 2500,
            averageLength: 50,
            longestStreak: 5,
            mostProductiveWeekday: "Tuesday",
            firstNoteDate: Date(),
            lastNoteDate: Date().addingTimeInterval(3600)
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(stats)

        let decoder = JSONDecoder()
        let decodedStats = try decoder.decode(ExportStatistics.self, from: data)

        #expect(decodedStats.totalNotes == stats.totalNotes)
        #expect(decodedStats.totalCharacters == stats.totalCharacters)
        #expect(decodedStats.averageLength == stats.averageLength)
        #expect(decodedStats.longestStreak == stats.longestStreak)
        #expect(decodedStats.mostProductiveWeekday == stats.mostProductiveWeekday)
    }

    @Test("GeoLocation initialization and properties")
    func geoLocation() {
        let location = GeoLocation(latitude: 37.5665, longitude: 126.9780, name: "Seoul")

        #expect(location.latitude == 37.5665)
        #expect(location.longitude == 126.9780)
        #expect(location.name == "Seoul")

        let locationWithoutName = GeoLocation(latitude: 40.7128, longitude: -74.0060, name: nil)
        #expect(locationWithoutName.name == nil)
    }

    @Test("GeoLocation Codable")
    func geoLocationCodable() throws {
        let location = GeoLocation(latitude: 51.5074, longitude: -0.1278, name: "London")

        let encoder = JSONEncoder()
        let data = try encoder.encode(location)

        let decoder = JSONDecoder()
        let decodedLocation = try decoder.decode(GeoLocation.self, from: data)

        #expect(decodedLocation.latitude == location.latitude)
        #expect(decodedLocation.longitude == location.longitude)
        #expect(decodedLocation.name == location.name)
    }

    @Test("EnhancedExportedNote initialization with all fields")
    func enhancedExportedNoteFullInit() {
        let location = GeoLocation(latitude: 35.6762, longitude: 139.6503, name: "Tokyo")
        let note = EnhancedExportedNote(
            id: "note-123",
            date: "2025-01-01",
            text: "Test note content",
            charCount: 17,
            audioRecordingIds: ["audio-1", "audio-2"],
            transcriptionStatus: "completed",
            mediaAttachmentIds: ["media-1"],
            deletedAt: "2025-01-02",
            createdAt: "2025-01-01T10:00:00Z",
            lastModified: "2025-01-01T11:00:00Z",
            tags: ["personal", "work"],
            links: ["https://example.com"],
            location: location
        )

        #expect(note.id == "note-123")
        #expect(note.date == "2025-01-01")
        #expect(note.text == "Test note content")
        #expect(note.charCount == 17)
        #expect(note.audioRecordingIds?.count == 2)
        #expect(note.transcriptionStatus == "completed")
        #expect(note.mediaAttachmentIds?.count == 1)
        #expect(note.deletedAt == "2025-01-02")
        #expect(note.createdAt == "2025-01-01T10:00:00Z")
        #expect(note.lastModified == "2025-01-01T11:00:00Z")
        #expect(note.tags?.count == 2)
        #expect(note.links?.count == 1)
        #expect(note.location?.name == "Tokyo")
    }

    @Test("EnhancedExportedNote initialization with minimal fields")
    func enhancedExportedNoteMinimalInit() {
        let note = EnhancedExportedNote(
            id: "note-456",
            date: "2025-01-01",
            text: "Simple note",
            charCount: 11,
            audioRecordingIds: nil
        )

        #expect(note.id == "note-456")
        #expect(note.date == "2025-01-01")
        #expect(note.text == "Simple note")
        #expect(note.charCount == 11)
        #expect(note.audioRecordingIds == nil)
        #expect(note.transcriptionStatus == nil)
        #expect(note.mediaAttachmentIds == nil)
        #expect(note.deletedAt == nil)
        #expect(note.createdAt == nil)
        #expect(note.lastModified == nil)
        #expect(note.tags == nil)
        #expect(note.links == nil)
        #expect(note.location == nil)
    }

    @Test("EnhancedExportedNote Codable")
    func enhancedExportedNoteCodable() throws {
        let note = EnhancedExportedNote(
            id: "note-789",
            date: "2025-01-01",
            text: "Codable test",
            charCount: 12,
            audioRecordingIds: ["audio-1"],
            tags: ["test"]
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(note)

        let decoder = JSONDecoder()
        let decodedNote = try decoder.decode(EnhancedExportedNote.self, from: data)

        #expect(decodedNote.id == note.id)
        #expect(decodedNote.date == note.date)
        #expect(decodedNote.text == note.text)
        #expect(decodedNote.charCount == note.charCount)
        #expect(decodedNote.audioRecordingIds?.first == "audio-1")
        #expect(decodedNote.tags?.first == "test")
    }

    @Test("AudioExportMetadata initialization and properties")
    func audioExportMetadata() {
        let createdAt = Date()
        let audio = AudioExportMetadata(
            id: "audio-123",
            noteId: "note-123",
            fileName: "recording.m4a",
            duration: 120.5,
            fileSize: 1_024_000,
            createdAt: createdAt,
            transcription: "Test transcription",
            transcriptionLanguage: "en"
        )

        #expect(audio.id == "audio-123")
        #expect(audio.noteId == "note-123")
        #expect(audio.fileName == "recording.m4a")
        #expect(audio.duration == 120.5)
        #expect(audio.fileSize == 1_024_000)
        #expect(audio.createdAt == createdAt)
        #expect(audio.transcription == "Test transcription")
        #expect(audio.transcriptionLanguage == "en")
    }

    @Test("AudioExportMetadata Codable")
    func audioExportMetadataCodable() throws {
        let audio = AudioExportMetadata(
            id: "audio-456",
            noteId: "note-456",
            fileName: "voice.m4a",
            duration: 60.0,
            fileSize: 512_000,
            createdAt: Date(),
            transcription: nil
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(audio)

        let decoder = JSONDecoder()
        let decodedAudio = try decoder.decode(AudioExportMetadata.self, from: data)

        #expect(decodedAudio.id == audio.id)
        #expect(decodedAudio.noteId == audio.noteId)
        #expect(decodedAudio.fileName == audio.fileName)
        #expect(decodedAudio.duration == audio.duration)
        #expect(decodedAudio.fileSize == audio.fileSize)
        #expect(decodedAudio.transcription == nil)
        #expect(decodedAudio.transcriptionLanguage == nil)
    }

    @Test("MediaExportMetadata initialization with all fields")
    func mediaExportMetadataFullInit() {
        let createdAt = Date()
        let media = MediaExportMetadata(
            id: "media-123",
            noteId: "note-123",
            fileName: "image.jpg",
            mimeType: "image/jpeg",
            fileSize: 2_048_000,
            createdAt: createdAt,
            type: "image",
            width: 1920,
            height: 1080,
            duration: nil,
            thumbnailFileName: "image_thumb.jpg",
            optimizedFileName: "image_optimized.jpg"
        )

        #expect(media.id == "media-123")
        #expect(media.noteId == "note-123")
        #expect(media.fileName == "image.jpg")
        #expect(media.mimeType == "image/jpeg")
        #expect(media.fileSize == 2_048_000)
        #expect(media.createdAt == createdAt)
        #expect(media.type == "image")
        #expect(media.width == 1920)
        #expect(media.height == 1080)
        #expect(media.duration == nil)
        #expect(media.thumbnailFileName == "image_thumb.jpg")
        #expect(media.optimizedFileName == "image_optimized.jpg")
    }

    @Test("MediaExportMetadata initialization with minimal fields")
    func mediaExportMetadataMinimalInit() {
        let media = MediaExportMetadata(
            id: "media-456",
            noteId: "note-456",
            fileName: "document.pdf",
            mimeType: "application/pdf",
            fileSize: 1_024_000,
            createdAt: Date(),
            type: nil
        )

        #expect(media.id == "media-456")
        #expect(media.noteId == "note-456")
        #expect(media.fileName == "document.pdf")
        #expect(media.mimeType == "application/pdf")
        #expect(media.fileSize == 1_024_000)
        #expect(media.type == nil)
        #expect(media.width == nil)
        #expect(media.height == nil)
        #expect(media.duration == nil)
        #expect(media.thumbnailFileName == nil)
        #expect(media.optimizedFileName == nil)
    }

    @Test("MediaExportMetadata Codable")
    func mediaExportMetadataCodable() throws {
        let media = MediaExportMetadata(
            id: "media-789",
            noteId: "note-789",
            fileName: "video.mp4",
            mimeType: "video/mp4",
            fileSize: 10_240_000,
            createdAt: Date(),
            type: "video",
            width: 1920,
            height: 1080,
            duration: 30.0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(media)

        let decoder = JSONDecoder()
        let decodedMedia = try decoder.decode(MediaExportMetadata.self, from: data)

        #expect(decodedMedia.id == media.id)
        #expect(decodedMedia.noteId == media.noteId)
        #expect(decodedMedia.fileName == media.fileName)
        #expect(decodedMedia.mimeType == media.mimeType)
        #expect(decodedMedia.fileSize == media.fileSize)
        #expect(decodedMedia.type == media.type)
        #expect(decodedMedia.width == media.width)
        #expect(decodedMedia.height == media.height)
        #expect(decodedMedia.duration == media.duration)
    }

    @Test("EnhancedExportData initialization with all fields")
    func enhancedExportDataFullInit() {
        let exportDate = Date()
        let notes = [
            EnhancedExportedNote(
                id: "note-1",
                date: "2025-01-01",
                text: "First note",
                charCount: 10,
                audioRecordingIds: nil
            ),
            EnhancedExportedNote(
                id: "note-2",
                date: "2025-01-02",
                text: "Second note",
                charCount: 11,
                audioRecordingIds: nil
            ),
        ]

        let audioMetadata = [
            AudioExportMetadata(
                id: "audio-1",
                noteId: "note-1",
                fileName: "audio1.m4a",
                duration: 60.0,
                fileSize: 1_024_000,
                createdAt: Date(),
                transcription: nil
            ),
        ]

        let mediaMetadata = [
            MediaExportMetadata(
                id: "media-1",
                noteId: "note-1",
                fileName: "image1.jpg",
                mimeType: "image/jpeg",
                fileSize: 2_048_000,
                createdAt: Date(),
                type: "image"
            ),
        ]

        let statistics = ExportStatistics(
            totalNotes: 2,
            totalCharacters: 21,
            averageLength: 10,
            longestStreak: 2,
            mostProductiveWeekday: "Monday",
            firstNoteDate: Date(),
            lastNoteDate: Date()
        )

        let exportData = EnhancedExportData(
            exportDate: exportDate,
            exportSource: "Mono App",
            notes: notes,
            audioMetadata: audioMetadata,
            mediaMetadata: mediaMetadata,
            statistics: statistics,
            schemaVersion: "2.0"
        )

        #expect(exportData.exportDate == exportDate)
        #expect(exportData.exportSource == "Mono App")
        #expect(exportData.notes.count == 2)
        #expect(exportData.audioMetadata?.count == 1)
        #expect(exportData.mediaMetadata?.count == 1)
        #expect(exportData.statistics?.totalNotes == 2)
        #expect(exportData.schemaVersion == "2.0")
    }

    @Test("EnhancedExportData initialization with minimal fields")
    func enhancedExportDataMinimalInit() {
        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test",
            notes: [],
            audioMetadata: nil,
            schemaVersion: "1.0"
        )

        #expect(exportData.exportSource == "Test")
        #expect(exportData.notes.isEmpty)
        #expect(exportData.audioMetadata == nil)
        #expect(exportData.mediaMetadata == nil)
        #expect(exportData.statistics == nil)
        #expect(exportData.schemaVersion == "1.0")
    }

    @Test("EnhancedExportData Codable")
    func enhancedExportDataCodable() throws {
        let notes = [
            EnhancedExportedNote(
                id: "note-1",
                date: "2025-01-01",
                text: "Test",
                charCount: 4,
                audioRecordingIds: nil
            ),
        ]

        let exportData = EnhancedExportData(
            exportDate: Date(),
            exportSource: "Test App",
            notes: notes,
            audioMetadata: nil,
            schemaVersion: "1.5"
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(exportData)

        let decoder = JSONDecoder()
        let decodedData = try decoder.decode(EnhancedExportData.self, from: data)

        #expect(decodedData.exportSource == exportData.exportSource)
        #expect(decodedData.notes.count == exportData.notes.count)
        #expect(decodedData.notes.first?.id == "note-1")
        #expect(decodedData.schemaVersion == exportData.schemaVersion)
    }
}
