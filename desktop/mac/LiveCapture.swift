import AVFoundation
import Foundation
import Speech

/// An engine tap borrows the buffer. Retain only owned samples across the queue boundary.
/// A multichannel interface can have a silent channel 0 even when another input is active.
struct CapturePacket: Sendable {
    let samples: [Float]
    let sampleRate: Double

    init?(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0,
              buffer.format.channelCount > 0 else { return nil }
        let count = Int(buffer.frameLength)
        let step = buffer.stride
        var input = data[0]
        if buffer.format.channelCount > 1 {
            var peak: Float = 0
            for channel in 0..<Int(buffer.format.channelCount) {
                for i in 0..<count {
                    let sample = abs(data[channel][i * step])
                    if sample > peak { peak = sample; input = data[channel] }
                }
            }
        }
        samples = step == 1 ? Array(UnsafeBufferPointer(start: input, count: count)) :
            (0..<count).map { input[$0 * step] }
        sampleRate = buffer.format.sampleRate
    }
}

/// Confined to LiveCapture. Encoding and measuring never run on the realtime tap or UI thread.
final class CaptureWriter {
    private var file: AVAudioFile?
    private let journal: RecordingJournal?
    private let format: AVAudioFormat
    private var frames: Int64 = 0
    private var lastSignal: Int64 = 0
    private(set) var levels = [Double]()
    var duration: Double { Double(frames) / format.sampleRate }
    var weak: Bool { Double(frames - lastSignal) >= format.sampleRate * 2 }
    var silent: Bool { lastSignal == 0 }

    init(url: URL, sampleRate: Double) throws {
        guard sampleRate.isFinite, sampleRate > 0 else { throw CocoaError(.featureUnsupported) }
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: min(96_000, Int(sampleRate * 3))
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        self.file = file
        format = file.processingFormat
        journal = RecordingJournal(take: url, sampleRate: sampleRate)
    }

    func append(_ packet: CapturePacket) throws -> AVAudioPCMBuffer {
        guard let file, packet.sampleRate == format.sampleRate,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(packet.samples.count)),
              let out = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = buffer.frameCapacity
        var sum = 0.0
        for (i, sample) in packet.samples.enumerated() {
            let value = sample.isFinite ? sample : 0
            out[i] = value
            sum += Double(value) * Double(value)
        }
        try file.write(from: buffer)
        journal?.append(buffer)
        frames += Int64(buffer.frameLength)
        let db = 10 * log10(max(1e-10, sum / Double(buffer.frameLength)))
        // Judge individual windows. A short phrase in a long, quiet take must still be transcribed.
        if db > -66 { lastSignal = frames }
        if levels.count == 96 { levels.removeFirst() }
        levels.append(min(0, max(-96, db)))
        return buffer
    }

    func finish() throws {
        guard let url = file?.url else { throw CocoaError(.fileWriteUnknown) }
        file = nil // Close and flush AAC, including on macOS 13 where close() is unavailable.
        journal?.close()
        // A full disk can spoil the last write of the m4a. The journal still has the sound.
        guard frames > 0, (try? RecordingJournal.restore(url)) != nil else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

struct CapturePreview {
    private var prefix = ""
    private(set) var text = ""
    private(set) var id: UUID?

    mutating func begin() -> UUID {
        let next = UUID()
        id = next
        prefix = text
        return next
    }

    mutating func update(_ value: String, id: UUID) {
        guard self.id == id, !value.isEmpty else { return }
        text = (prefix.isEmpty ? value : prefix + " " + value)
    }

    mutating func end() { id = nil }
}

struct CaptureSnapshot: Sendable {
    let source: AudioInput?
    let duration: Double
    let levels: [Double]
    let text: String
    let preview: String
    let weak: Bool
    let silent: Bool
    let paused: Bool
    let interrupted: Bool
}

/// Exactly one AVAudioEngine per take. Each saved PCM block drives both the meter and
/// the local partial recognizer. Only the file recognizer owns the final transcript.
actor LiveCapture {
    nonisolated let url: URL
    private let engine = AVAudioEngine()
    private var source: AudioInput?
    private var writer: CaptureWriter?
    private var input: AsyncStream<CapturePacket>.Continuation?
    private var consumer: Task<Void, Never>?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var speechTask: SFSpeechRecognitionTask?
    private var dictationInput: AsyncStream<CapturePacket>.Continuation?
    private var dictationTask: Task<Void, Never>?
    private var tryDictation = false
    private var preview = CapturePreview()
    private var speechState = "speechDenied"
    private var segmentStart = 0.0
    private var paused = false
    private var interrupted = false
    private var lastPacketAt = ContinuousClock.now

    init(url: URL) { self.url = url }

    func start(speechAllowed: Bool, selectedUID: String?) throws {
        let mic = engine.inputNode
        if let selectedUID {
            guard let chosen = AudioInput.available().first(where: { $0.uid == selectedUID }) else {
                throw CocoaError(.fileNoSuchFile)
            }
            // Bind this take only. Never mutate the system default or reroute an active capture.
            try mic.auAudioUnit.setDeviceID(chosen.id)
            guard mic.auAudioUnit.deviceID == chosen.id else { throw CocoaError(.featureUnsupported) }
        }
        source = AudioInput.describe(mic.auAudioUnit.deviceID) ?? AudioInput.systemDefault
        let format = mic.outputFormat(forBus: 0)
        guard mic.inputFormat(forBus: 0).channelCount > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32, format.sampleRate > 0 else {
            throw CocoaError(.featureUnsupported)
        }
        writer = try CaptureWriter(url: url, sampleRate: format.sampleRate)
        if speechAllowed {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
            #if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
            if #available(macOS 26.0, *) { tryDictation = true }
            #endif
            speechState = tryDictation || (recognizer?.supportsOnDeviceRecognition == true && recognizer?.isAvailable == true) ?
                "onDevice" : "speechUnavailable"
        }
        let (stream, sink) = AsyncStream<CapturePacket>.makeStream(bufferingPolicy: .bufferingOldest(64))
        input = sink
        mic.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, _ in
            guard let packet = CapturePacket(buffer) else { return }
            // A stalled disk must not create an unbounded audio backlog or lose samples silently.
            if case .dropped = sink.yield(packet) { sink.finish() }
        }
        do {
            engine.prepare()
            try engine.start()
            source = AudioInput.describe(mic.auAudioUnit.deviceID) ?? source
            if let selectedUID, source?.uid != selectedUID { throw CocoaError(.featureUnsupported) }
        } catch {
            closeInput()
            writer = nil
            throw error
        }
        lastPacketAt = .now
        consumer = Task {
            for await packet in stream {
                guard !paused, !interrupted, let writer else { continue }
                do {
                    let pcm = try writer.append(packet)
                    lastPacketAt = .now
                    if speechState == "onDevice" {
                        #if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
                        if #available(macOS 26.0, *), tryDictation {
                            if dictationInput == nil { beginDictation() }
                            if let dictationInput, case .enqueued = dictationInput.yield(packet) { continue }
                            // Limit preview memory. A stalled model cannot block the file writer.
                            tryDictation = false
                            endPreview()
                        }
                        #endif
                        if request == nil || writer.duration - segmentStart >= 45 { beginPreview() }
                        request?.append(pcm)
                    }
                } catch {
                    interrupt()
                    return
                }
            }
            if input != nil { interrupt() }
        }
    }

    #if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
    @available(macOS 26.0, *)
    private func beginDictation() {
        let (stream, sink) = AsyncStream<CapturePacket>.makeStream(bufferingPolicy: .bufferingOldest(64))
        dictationInput = sink
        let id = preview.begin()
        dictationTask = Task { [weak self] in
            do {
                try await KoreanDictation.preview(stream) { [weak self] text, _ in
                    await self?.receive(text, id: id, final: false, failed: false)
                }
            } catch { /* Missing asset or analyzer failure uses local SFSpeech on the next packet. */ }
            await self?.dictationEnded(id: id)
        }
    }

    private func dictationEnded(id: UUID) {
        guard preview.id == id else { return }
        tryDictation = false
        endPreview()
    }
    #endif

    private func beginPreview() {
        endPreview()
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            speechState = "speechUnavailable"
            return
        }
        let id = preview.begin()
        segmentStart = writer?.duration ?? 0
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.request = request
        speechTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let final = result?.isFinal == true
            let failure = error as NSError?
            let empty = failure?.domain == "kAFAssistantErrorDomain" && failure?.code == 1110
            let failed = failure != nil && !empty && !final
            Task { await self?.receive(text, id: id, final: final || empty, failed: failed) }
        }
    }

    private func receive(_ text: String, id: UUID, final: Bool, failed: Bool) {
        guard preview.id == id else { return }
        preview.update(text, id: id)
        if final || failed { endPreview() }
        if failed { speechState = "previewFailed" }
    }

    private func endPreview() {
        preview.end()
        dictationInput?.finish()
        dictationTask?.cancel()
        dictationInput = nil
        dictationTask = nil
        request?.endAudio()
        speechTask?.cancel()
        request = nil
        speechTask = nil
    }

    func setPaused(_ value: Bool) throws {
        guard input != nil, !interrupted, paused != value else { throw CocoaError(.featureUnsupported) }
        if value {
            engine.pause()
            endPreview()
        } else {
            try engine.start()
            lastPacketAt = .now
        }
        paused = value
    }

    private func closeInput() {
        guard let input else { return }
        self.input = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        input.finish()
    }

    private func interrupt() {
        interrupted = true
        closeInput()
        endPreview()
    }

    func status() -> CaptureSnapshot {
        if input != nil, !paused,
           !engine.isRunning || lastPacketAt.duration(to: .now) > .seconds(3) { interrupt() }
        let stalled = writer?.duration == 0 && lastPacketAt.duration(to: .now) > .seconds(2)
        return CaptureSnapshot(source: source, duration: writer?.duration ?? 0, levels: writer?.levels ?? [],
                               text: preview.text, preview: speechState, weak: stalled || writer?.weak == true,
                               silent: writer?.silent ?? true, paused: paused, interrupted: interrupted)
    }

    func stop() async throws -> CaptureSnapshot {
        closeInput()
        await consumer?.value
        consumer = nil
        endPreview()
        guard let writer else { throw CocoaError(.fileWriteUnknown) }
        try writer.finish()
        return status()
    }

    func discard() async {
        closeInput()
        consumer?.cancel()
        await consumer?.value
        consumer = nil
        endPreview()
        writer = nil
        try? FileManager.default.removeItem(at: url)
        RecordingJournal.remove(for: url)
    }
}
