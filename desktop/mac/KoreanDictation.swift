#if compiler(>=6.2) && !TEUM_LEGACY_SPEECH
import AVFoundation
import Foundation
import Speech

/// Only called after the host has checked Speech permission. No asset requests or server path.
@available(macOS 26.0, *)
enum KoreanDictation {
    private static func module() async throws -> DictationTranscriber {
        guard let locale = await DictationTranscriber.installedLocales.first(where: {
            $0.identifier.replacingOccurrences(of: "_", with: "-") == "ko-KR"
        }) else { throw CocoaError(.featureUnsupported) }
        return DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
    }

    /// SpeechAnalyzer reads a file incrementally, including AAC produced by CaptureWriter.
    static func file(_ url: URL) async throws -> String {
        let transcriber = try await module()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0, file.processingFormat.sampleRate > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        let deadline = ContinuousClock.now.advanced(by: .seconds(max(45, duration * 2)))
        let watchdog = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            await analyzer.cancelAndFinishNow()
        }
        defer { watchdog.cancel() }
        return try await withTaskCancellationHandler {
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
            var text = ""
            for try await result in transcriber.results where result.isFinal {
                text += String(result.text.characters)
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// Consume the recording's own input packets without opening a second microphone.
    static func preview(_ input: AsyncStream<CapturePacket>,
                        update: @escaping @Sendable (String, Bool) async -> Void) async throws {
        let transcriber = try await module()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw CocoaError(.featureUnsupported)
        }
        let converter = DictationConverter(format: format)
        let sequence = input.map { @Sendable packet in try await converter.convert(packet) }
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await analyzer.start(inputSequence: sequence)
            var prefix = ""
            for try await result in transcriber.results {
                try Task.checkCancellation()
                let text = prefix + String(result.text.characters)
                if result.isFinal { prefix = text }
                await update(text, result.isFinal)
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}

/// The analyzer may require a different sample rate and encoding from the recording device.
/// Keep one converter per stream, so resampling is continuous across tap buffers.
@available(macOS 26.0, *)
private actor DictationConverter {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?
    init(format: AVAudioFormat) { self.format = format }

    func convert(_ packet: CapturePacket) throws -> AnalyzerInput {
        if converter == nil {
            guard let source = AVAudioFormat(standardFormatWithSampleRate: packet.sampleRate, channels: 1) else {
                throw CocoaError(.featureUnsupported)
            }
            converter = AVAudioConverter(from: source, to: format)
            converter?.primeMethod = .none
        }
        let count = AVAudioFrameCount(packet.samples.count)
        let capacity = AVAudioFrameCount(ceil(Double(count) * format.sampleRate / packet.sampleRate)) + 32
        guard let converter, converter.inputFormat.sampleRate == packet.sampleRate,
              let source = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: count),
              let destination = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
              let samples = source.floatChannelData?[0] else { throw CocoaError(.featureUnsupported) }
        source.frameLength = count
        packet.samples.withUnsafeBufferPointer { bytes in
            if let start = bytes.baseAddress { samples.update(from: start, count: bytes.count) }
        }
        var error: NSError?
        var provided = false
        let status = converter.convert(to: destination, error: &error) { _, output in
            if provided { output.pointee = .noDataNow; return nil }
            provided = true
            output.pointee = .haveData
            return source
        }
        guard status != .error, destination.frameLength > 0 else { throw error ?? CocoaError(.featureUnsupported) as NSError }
        return AnalyzerInput(buffer: destination)
    }
}
#endif
