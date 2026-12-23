import AVFoundation
import Foundation
import Testing
import TeumCore
@testable import TeumApple

@Suite("Voice capture · synthetic PCM, no microphone or Speech entitlement")
struct LiveVoiceCaptureTests {
    private func pcm(_ amplitude: Float, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let count: AVAudioFrameCount = 4_410
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        let channel = try #require(buffer.floatChannelData?[0])
        for i in 0..<Int(count) {
            channel[i] = amplitude * sin(2 * Float.pi * 440 * Float(i) / 44_100)
        }
        return buffer
    }

    private func recordings() throws -> (root: URL, take: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("teum-voice-" + UUID().uuidString)
        let folder = root.appendingPathComponent("AudioRecordings")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (root, folder.appendingPathComponent("recording_\(UUID().uuidString).m4a"))
    }

    /// The files on disk at the moment of a kill are the files of a writer that was never closed.
    @Test("A killed app loses nothing it recorded, twice in a row, and a kept take does not come back")
    func killed() throws {
        let (live, url) = try recordings()
        let root = live.appendingPathExtension("after")
        defer { for folder in [live, root] { try? FileManager.default.removeItem(at: folder) } }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let take = try VoicePCMWriter(url: url, format: format)
        for _ in 0..<80 { take.consume(try pcm(0.3, format: format)) }
        try FileManager.default.copyItem(at: live, to: root)
        let folder = root.appendingPathComponent("AudioRecordings")
        let cut = folder.appendingPathComponent(url.lastPathComponent)
        #expect((try? AVAudioFile(forReading: cut)) == nil, "the m4a alone is lost")
        #expect(RecordingJournal.interrupted(in: url.deletingLastPathComponent()).isEmpty, "a running take is left alone")
        for _ in 0..<2 {
            let (found, failed) = RecordingJournal.rebuild(RecordingJournal.interrupted(in: folder), into: folder)
            #expect(failed == 0)
            #expect(found.map(\.url.lastPathComponent) == [url.lastPathComponent])
            #expect((7.5 ... 8.3).contains(try #require(found.first).duration))
        }
        let sound = try AVAudioFile(forReading: cut)
        let decoded = try #require(AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(sound.length)))
        try sound.read(into: decoded)
        #expect(VoicePCMWriter.power(of: decoded) > -20)
        RecordingJournal.remove(for: cut)
        #expect(RecordingJournal.interrupted(in: folder).isEmpty)
        #expect(FileManager.default.fileExists(atPath: cut.path))
        take.close()
        #expect(RecordingJournal.duration(of: url) != nil)
    }

    @Test("One PCM feed drives the meter, recognition and playable AAC with pause gaps removed")
    func stream() throws {
        let (root, url) = try recordings()
        defer { try? FileManager.default.removeItem(at: root) }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let take = try VoicePCMWriter(url: url, format: format)
        let quiet = try pcm(0, format: format)
        let signal = try pcm(0.5, format: format)
        var heard: [Float] = []
        take.setSpeechInput { heard.append($0.floatChannelData![0][1]) }
        for _ in 0..<25 { take.consume(quiet) }
        #expect(take.snapshot.level <= -100)
        #expect(take.snapshot.lowInput)
        take.setPaused(true)
        take.consume(signal)
        #expect(heard.count == 25)
        #expect(take.snapshot.elapsed == 2.5)
        take.setPaused(false)
        for _ in 0..<5 { take.consume(signal) }
        #expect(!take.snapshot.lowInput)
        #expect((-10 ... -8).contains(take.snapshot.level))
        #expect(heard.count == 30)
        #expect(heard.first == 0)
        #expect(heard.last == signal.floatChannelData?[0][1])
        take.setSpeechInput(nil)
        take.consume(quiet)
        #expect(take.snapshot.elapsed == 3.1)
        take.close()
        take.consume(signal)
        #expect(heard.count == 30)
        #expect(!take.snapshot.failed)
        let reopened = try AVAudioFile(forReading: url)
        #expect(abs(Double(reopened.length) / reopened.processingFormat.sampleRate - 3.1) < 0.08)
        let output = try #require(AVAudioPCMBuffer(pcmFormat: reopened.processingFormat, frameCapacity: 4410))
        try reopened.read(into: output)
        #expect(VoicePCMWriter.power(of: output) < -65)
        reopened.framePosition = 2 * 44_100 + 35_280
        try reopened.read(into: output)
        #expect(VoicePCMWriter.power(of: output) > -20)
    }

    @Test("Partial hypotheses replace each other, windows join once, stale results cannot leak into another take")
    func preview() {
        var live = VoicePreview()
        let first = live.beginWindow()
        live.receive("오늘", from: first)
        live.receive("오늘 하루", from: first)
        #expect(live.text == "오늘 하루")
        let second = live.beginWindow()
        live.receive("이전 인식 결과", from: first)
        live.receive("좋았다", from: second)
        #expect(live.text == "오늘 하루 좋았다")
        live.suspend()
        live.receive("무시", from: second)
        #expect(live.text == "오늘 하루 좋았다")
        live = VoicePreview()
        let nextTake = live.beginWindow()
        live.receive("잘못된 업데이트", from: second)
        #expect(live.text.isEmpty)
        live.receive("새 메모", from: nextTake)
        #expect(live.text == "새 메모")
    }

    @Test("Failed recognition keeps the saved preview, and final text only fills an untouched empty note")
    func finalText() throws {
        let id = UUID()
        let clip = AudioRecording(noteId: id, fileName: "take.m4a", transcription: "잘 들리는")
        var note = DayNote(id: id, date: Date(), text: "", audioRecordingIds: [clip.id], transcriptionStatus: .pending)
        let job = VoiceTranscriptionJob(note: note, recording: clip)
        let failed = try #require(job.resolve(note: note, audio: clip, result: nil))
        #expect(failed.note.transcriptionStatus == .failed)
        #expect(failed.note.text.isEmpty)
        #expect(failed.audio.transcription == clip.transcription)
        let words = (text: "잘 들리는 문장", detectedLanguage: Optional("ko"))
        let complete = try #require(job.resolve(note: note, audio: clip, result: words))
        #expect(complete.note.transcriptionStatus == .completed)
        #expect(complete.note.text == words.text)
        #expect(complete.audio.transcription == words.text)
        #expect(complete.audio.transcriptionLanguage == "ko")
        note.text = "직접 쓴 제목"
        let edited = try #require(job.resolve(note: note, audio: clip, result: words))
        #expect(edited.note.text == "직접 쓴 제목")
        #expect(edited.audio.transcription == words.text)
        note.audioRecordingIds = [UUID(), clip.id]
        let older = try #require(job.resolve(note: note, audio: clip, result: words))
        #expect(older.note.transcriptionStatus == .pending)
        #expect(older.audio.transcription == words.text)
        note.deletedAt = Date()
        #expect(job.resolve(note: note, audio: clip, result: words) == nil)
        note.deletedAt = nil
        note.audioRecordingIds = []
        #expect(job.resolve(note: note, audio: clip, result: words) == nil)
        note.audioRecordingIds = [clip.id]
        var replaced = clip
        replaced.transcription = "직접 다시 전사한 문장"
        #expect(job.resolve(note: note, audio: replaced, result: words) == nil)
        replaced = clip
        replaced.fileName = "different.m4a"
        #expect(job.resolve(note: note, audio: replaced, result: words) == nil)
    }

    @Test("Capture refuses an incompatible PCM source before the encoder or Speech sees it")
    func wrongFormat() throws {
        let (root, url) = try recordings()
        defer { try? FileManager.default.removeItem(at: root) }
        let mono = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let stereo = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        #expect(throws: AudioRecordingError.self) { try VoicePCMWriter(url: url, format: stereo) }
        let take = try VoicePCMWriter(url: url, format: mono)
        var sent = false
        take.setSpeechInput { _ in sent = true }
        take.consume(try pcm(0.3, format: stereo))
        #expect(take.snapshot.failed)
        #expect(take.snapshot.elapsed == 0)
        #expect(!sent)
        take.close()
    }
}
