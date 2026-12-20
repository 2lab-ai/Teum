import AVFoundation
import Foundation

#if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
/// Feed the same on-device implementation as LiveCapture, never a system microphone.
@main
struct DictationProbe {
    actor Results {
        var partials = 0
        var finals = 0
        var beforeEnd = 0
        private let start = ContinuousClock.now
        var firstPartial: Duration?
        var changes = 0
        var previous = ""
        var ended = false
        func update(_ value: String, final: Bool) {
            if final { finals += 1 }
            else if !value.isEmpty {
                partials += 1
                if !ended {
                    if firstPartial == nil { firstPartial = start.duration(to: .now) }
                    if previous != value { changes += 1; previous = value }
                    beforeEnd += 1
                }
            }
        }
        func end() { ended = true }
    }

    static func main() async throws {
        guard #available(macOS 26.0, *), CommandLine.arguments.count == 2 else { throw CocoaError(.featureUnsupported) }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: file) }
        let writer = try CaptureWriter(url: file, sampleRate: format.sampleRate)
        let (stream, sink) = AsyncStream<CapturePacket>.makeStream(bufferingPolicy: .bufferingOldest(64))
        let results = Results()
        let consumer = Task {
            try await KoreanDictation.preview(stream) { text, final in
                await results.update(text, final: final)
            }
        }
        let frames: AVAudioFrameCount = 1024
        let start = ContinuousClock.now
        while source.framePosition < source.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            try source.read(into: buffer)
            guard let packet = CapturePacket(buffer) else { break }
            _ = try writer.append(packet)
            if case .dropped = sink.yield(packet) { throw CocoaError(.fileWriteUnknown) }
            try await Task.sleep(until: start.advanced(by: .seconds(writer.duration)), clock: .continuous)
        }
        try writer.finish()
        await results.end()
        sink.finish()
        consumer.cancel()
        do { try await consumer.value } catch is CancellationError { }
        let text = try await LocalTranscriber.transcribeAuthorizedFile(file)
        let count = await results.beforeEnd
        let hangul = text.unicodeScalars.filter { (0xAC00...0xD7A3).contains($0.value) }.count
        print("Korean Dictation · partials before end \(count), total \(await results.partials), live final segments \(await results.finals), saved AAC final Hangul \(hangul), duration \(writer.duration)")
        let changes = await results.changes
        guard let elapsed = await results.firstPartial, count >= 2, changes >= 2, hangul >= 5,
              elapsed < .seconds(writer.duration) else { throw CocoaError(.fileReadCorruptFile) }
        print("Live 1024-frame input · first partial at \(elapsed), changed partials \(changes)")
    }
}
#endif
