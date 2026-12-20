import AVFoundation
import Foundation

@main
@MainActor
struct AudioProbe {
    static func write(_ url: URL, amplitude: Float) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames: AVAudioFrameCount = 44_100
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            samples[index] = amplitude == 0 ? 0 : amplitude * sin(Float(index) * 0.04)
        }
        try file.write(from: buffer)
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("teum-audio-probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let silent = root.appendingPathComponent("silent.wav")
        let tone = root.appendingPathComponent("tone.wav")
        try write(silent, amplitude: 0)
        try write(tone, amplitude: 0.2)
        let silentResult = Audio.analyze(silent)
        let toneResult = Audio.analyze(tone)
        precondition(silentResult.silent, "silent input must be detected")
        precondition(!toneResult.silent, "audible input must not be detected as silent")
        precondition(toneResult.level > silentResult.level, "audible input must have a higher level")
        print("Teum audio analysis: silent and audible fixtures passed")
    }
}
