import Accelerate
import AVFoundation
import Foundation
import TeumCore

/// A hypothesis replaces its predecessor. An Apple Speech window can end
/// before the recording does, so keep completed words across window changes.
public struct VoicePreview: Equatable, Sendable {
    public enum State: Sendable { case preparing, listening, permissionRequired, unavailable, paused }
    public private(set) var text = ""
    public private(set) var state: State = .preparing
    private var prefix = ""
    private var window: UUID?

    mutating func beginWindow() -> UUID {
        let id = UUID()
        window = id
        prefix = text
        state = .listening
        return id
    }

    func accepts(_ id: UUID) -> Bool { window == id }

    mutating func receive(_ hypothesis: String, from id: UUID) {
        guard accepts(id) else { return }
        let words = hypothesis.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        text = prefix.isEmpty ? words : prefix + " " + words
    }

    mutating func suspend(_ reason: State = .paused) {
        window = nil
        state = reason
    }
}

/// A file recognition result belongs to one recording. The user can edit
/// the note, add another take, delete it, or retranscribe while it runs.
public struct VoiceTranscriptionJob {
    private let noteID: UUID
    private let wasEmpty: Bool
    private let recordingID: UUID
    private let filename: String
    private let preview: String?

    public init(note: DayNote, recording: AudioRecording) {
        noteID = note.id
        wasEmpty = note.text.isEmpty
        recordingID = recording.id
        filename = recording.fileName
        preview = recording.transcription
    }

    public func resolve(note: DayNote, audio: AudioRecording, result: (text: String, detectedLanguage: String?)?)
        -> (note: DayNote, audio: AudioRecording)? {
        guard note.id == noteID, !note.isDeleted, note.audioRecordingIds?.contains(recordingID) == true,
              audio.noteId == noteID, audio.id == recordingID, audio.fileName == filename,
              audio.transcription == preview else { return nil }
        var updated = note
        var track = audio
        let newest = note.audioRecordingIds?.first == recordingID
        if let result, !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            track.transcription = result.text
            track.transcriptionLanguage = result.detectedLanguage
            if newest {
                if wasEmpty && note.text.isEmpty { updated.text = result.text }
                updated.transcriptionStatus = .completed
            }
        } else if newest {
            updated.transcriptionStatus = .failed
        }
        return (updated, track)
    }
}

/// One producer (the engine tap). Closing the AAC file, pausing, and
/// replacing the optional speech sink are serialized against the tap.
/// The audio thread never waits for SwiftUI or a recognizer response.
final class VoicePCMWriter: @unchecked Sendable {
    struct Snapshot {
        var level: Float = -160
        var elapsed: TimeInterval = 0
        var lowInput = false
        var failed = false
        var paused = false
        var reachedEnd = false
    }

    let url: URL
    private let lock = NSLock()
    private var file: AVAudioFile?
    private let journal: RecordingJournal?
    private var speechInput: ((AVAudioPCMBuffer) -> Void)?
    private var meter = Snapshot()
    private var frames: Int64 = 0
    private var lastSignal: TimeInterval = 0

    init(url: URL, format: AVAudioFormat) throws {
        guard format.channelCount == 1, format.sampleRate > 0, format.commonFormat == .pcmFormatFloat32,
              !format.isInterleaved else { throw AudioRecordingError.conversionFailed }
        self.url = url
        file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        journal = RecordingJournal(take: url, sampleRate: format.sampleRate)
    }

    var snapshot: Snapshot { lock.withLock { meter } }

    func setSpeechInput(_ input: ((AVAudioPCMBuffer) -> Void)?) {
        lock.withLock { speechInput = file == nil ? nil : input }
    }

    func setPaused(_ paused: Bool) {
        lock.withLock { meter.paused = paused }
    }

    func consume(_ pcm: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, !meter.paused, !meter.failed, pcm.frameLength > 0 else { return }
            do {
                // A route can attach a different layout tag to the same mono PCM.
                guard pcm.format.commonFormat == .pcmFormatFloat32, !pcm.format.isInterleaved,
                      pcm.format.channelCount == 1, pcm.format.sampleRate == file.processingFormat.sampleRate else {
                    throw AudioRecordingError.conversionFailed
                }
                try file.write(from: pcm)
                journal?.append(pcm)
            } catch {
                meter.failed = true
                return
            }
            frames += Int64(pcm.frameLength)
            meter.elapsed = Double(frames) / pcm.format.sampleRate
            meter.level = Self.power(of: pcm)
            if meter.level > -65 { lastSignal = meter.elapsed }
            meter.lowInput = meter.elapsed - lastSignal >= 2
            speechInput?(pcm)
        }
    }

    static func power(of pcm: AVAudioPCMBuffer) -> Float {
        guard pcm.frameLength > 0, let samples = pcm.floatChannelData?[0] else { return -160 }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(pcm.frameLength))
        guard rms.isFinite, rms > 0 else { return -160 }
        return min(0, max(-160, 20 * log10f(rms)))
    }

    func close() {
        lock.withLock {
            speechInput = nil
            file = nil // Finalize the AAC container before reopening for validation.
            journal?.close()
        }
    }

    #if TEUM_CAPTURE && targetEnvironment(simulator)
    func finishFixture(failed: Bool) {
        lock.withLock {
            meter.failed = meter.failed || failed
            meter.reachedEnd = true
        }
    }
    #endif
}

#if os(iOS)
/// The recorder owns the only microphone. A muted mixer converts route-dependent
/// hardware rates and channel counts to a stable mono format for both consumers.
final class MicrophoneCapture {
    let writer: VoicePCMWriter
    private let engine: AVAudioEngine
    private let mixer = AVAudioMixerNode()
    private var tapInstalled = false

    #if TEUM_CAPTURE && targetEnvironment(simulator)
    static var useFixture: Bool { ProcessInfo.processInfo.arguments.contains("--teum-voice-fixture") }
    private var fixture: Task<Void, Never>?
    #endif

    init(url: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else {
            throw AudioRecordingError.conversionFailed
        }
        writer = try VoicePCMWriter(url: url, format: format)
        engine = AVAudioEngine()
        #if TEUM_CAPTURE && targetEnvironment(simulator)
        if Self.useFixture {
            let file = try AVAudioFile(forReading: URL.documentsDirectory.appendingPathComponent("TeumVoiceFixture.wav"))
            guard file.processingFormat.channelCount == 1, file.processingFormat.sampleRate == format.sampleRate,
                  file.length > 0 else { throw AudioRecordingError.invalidURL }
            fixture = Task.detached { [writer] in
                do {
                    while !Task.isCancelled, file.framePosition < file.length {
                        if !writer.snapshot.paused {
                            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2_205) else {
                                throw AudioRecordingError.conversionFailed
                            }
                            try file.read(into: pcm)
                            guard pcm.frameLength > 0 else { break }
                            writer.consume(pcm)
                        }
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    writer.finishFixture(failed: false)
                } catch {
                    if !Task.isCancelled { writer.finishFixture(failed: true) }
                }
            }
            return
        }
        #endif
        let input = engine.inputNode
        let native = input.outputFormat(forBus: 0)
        guard native.sampleRate > 0, native.channelCount > 0 else { throw AudioRecordingError.recordingFailed }
        engine.attach(mixer)
        engine.connect(input, to: mixer, format: native)
        engine.connect(mixer, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        mixer.installTap(onBus: 0, bufferSize: 2_048, format: format) { [writer] buffer, _ in
            writer.consume(buffer)
        }
        tapInstalled = true
        engine.prepare()
        do { try engine.start() }
        catch {
            stop()
            throw error
        }
    }

    var isRecording: Bool {
        #if TEUM_CAPTURE && targetEnvironment(simulator)
        if Self.useFixture { return fixture != nil && !writer.snapshot.paused }
        #endif
        return engine.isRunning
    }

    func pause() {
        writer.setPaused(true)
        if engine.isRunning { engine.pause() }
    }

    func resume() throws {
        if tapInstalled {
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
        }
        writer.setPaused(false)
    }

    func stop() {
        #if TEUM_CAPTURE && targetEnvironment(simulator)
        fixture?.cancel()
        fixture = nil
        #endif
        if tapInstalled {
            engine.stop()
            mixer.removeTap(onBus: 0)
            tapInstalled = false
        }
        writer.close()
    }

    deinit { stop() }
}
#endif
