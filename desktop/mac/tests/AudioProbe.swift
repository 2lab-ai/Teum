import AVFoundation
import CoreAudio
import Foundation

/// Exercise the production code without opening a device, changing permissions or writing notes.
@main
@MainActor
struct AudioProbe {
    static func packet(_ amplitude: Float, rate: Double = 48_000, channels: AVAudioChannelCount = 1) -> CapturePacket {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let frames = AVAudioFrameCount(rate / 10)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for c in 0..<Int(channels) {
            let samples = buffer.floatChannelData![c]
            for i in 0..<Int(frames) {
                samples[i] = c == Int(channels) - 1 ? amplitude * sin(Float(i) * 0.04) : 0
            }
        }
        let result = CapturePacket(buffer)!
        // The audio engine is free to reuse its tap buffer after the callback.
        buffer.floatChannelData![Int(channels) - 1][0] = 1
        precondition(result.samples[0] == 0)
        return result
    }

    static func main() async throws {
        let onBoard = AudioInput(id: 3, uid: "local", name: "MacBook Pro 마이크", transport: kAudioDeviceTransportTypeBuiltIn)
        let external = AudioInput(id: 4, uid: "usb", name: "MacBook Pro Microphone", transport: kAudioDeviceTransportTypeUSB)
        let desktop = AudioInput(id: 5, uid: "desktop", name: "iMac Microphone", transport: kAudioDeviceTransportTypeBuiltIn)
        precondition(onBoard.isMacBookMicrophone && !external.isMacBookMicrophone && !desktop.isMacBookMicrophone)
        // Optional metadata-only check. Never start an engine or query the contents of any input.
        if CommandLine.arguments.contains("--input-info") {
            let current = AudioInput.systemDefault
            let available = AudioInput.available()
            print("HAL inputs=\(available.count) defaultPresent=\(current != nil) builtInMacBook=\(current?.isMacBookMicrophone == true)")
            if let current { precondition(!current.name.isEmpty && !current.uid.isEmpty) }
            return
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("teum-audio-probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let takes = root.appendingPathComponent("attachments")
        try FileManager.default.createDirectory(at: takes, withIntermediateDirectories: true)
        for rate in [16_000.0, 44_100, 48_000] {
            for amplitude: Float in [0, 0.2] {
                let url = takes.appendingPathComponent(UUID().uuidString + ".m4a")
                let writer = try CaptureWriter(url: url, sampleRate: rate)
                for _ in 0..<25 { _ = try writer.append(packet(0, rate: rate)) }
                precondition(writer.weak && writer.silent && writer.levels.allSatisfy { $0 <= -90 })
                for _ in 0..<5 {
                    let forwarded = try writer.append(packet(amplitude, rate: rate, channels: 2))
                    precondition(forwarded.frameLength == Int(rate / 10))
                    precondition(forwarded.format.channelCount == 1 && forwarded.format.sampleRate == rate)
                    precondition(abs(forwarded.floatChannelData![0][30] - amplitude * sin(1.2)) < 0.001)
                }
                precondition(writer.silent == (amplitude == 0))
                precondition(writer.weak == (amplitude == 0))
                precondition(writer.levels.contains(where: { $0 > -35 }) == (amplitude != 0))
                for _ in 0..<100 { _ = try writer.append(packet(0, rate: rate)) }
                precondition(writer.silent == (amplitude == 0), "Trailing silence must not erase a short utterance")
                precondition(writer.levels.count <= 96 && abs(writer.duration - 13) < 0.01)
                try writer.finish()
                let file = try AVAudioFile(forReading: url)
                let decoded = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
                try file.read(into: decoded)
                let decodedAudio = CapturePacket(decoded)!
                precondition(decodedAudio.samples.contains(where: { abs($0) > 0.02 }) == (amplitude != 0))
                precondition(abs(Double(decoded.frameLength) / rate - 13) < 0.2)
            }
        }
        let text1 = "실시간"
        let text2 = "실시간 메모"
        var preview = CapturePreview()
        let first = preview.begin()
        preview.update(text1, id: first)
        precondition(preview.text == text1)
        preview.update(text2, id: first)
        precondition(preview.text == text2, "Partial revisions must replace the previous hypothesis")
        preview.end()
        let second = preview.begin()
        preview.update("stale callback", id: first)
        preview.update("이어쓰기", id: second)
        precondition(preview.text == text2 + " 이어쓰기")
        preview.end()
        preview.update("after stop", id: second)
        precondition(preview.text == text2 + " 이어쓰기")
        let audio = try Audio(home: root)
        try await recovery(root: root, audio: audio)
        for action in ["pause", "resume", "stop", "transcribe", "play", "selectInput"] {
            audio.handle(action: action, name: "../bad.m4a") { result in
                precondition(result["ok"] as? Bool == false)
            }
        }
        print("Teum capture: 6 AAC round trips, takes recovered after a kill, mono/stereo, silence, levels, short speech, URL and stale result checks passed")
    }

    /// The files on disk at the moment of a kill are the files of a writer that was never closed.
    private static func recovery(root: URL, audio: Audio) async throws {
        func ask(_ action: String, _ name: String? = nil) async -> [String: Any] {
            await withCheckedContinuation { done in audio.handle(action: action, name: name) { value in
                nonisolated(unsafe) let value = value
                done.resume(returning: value)
            } }
        }
        let files = FileManager.default
        let takes = root.appendingPathComponent("attachments"), journals = root.appendingPathComponent("capture")
        for file in try files.contentsOfDirectory(at: takes, includingPropertiesForKeys: nil) { RecordingJournal.remove(for: file) }
        let before = try files.contentsOfDirectory(atPath: journals.path)
        precondition(before.isEmpty, "\(before)")

        let live = root.appendingPathComponent("live/attachments")
        try files.createDirectory(at: live, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".m4a", short = UUID().uuidString + ".m4a"
        let writer = try CaptureWriter(url: live.appendingPathComponent(name), sampleRate: 48_000)
        let tap = try CaptureWriter(url: live.appendingPathComponent(short), sampleRate: 48_000)
        for _ in 0..<80 { _ = try writer.append(packet(0.2, rate: 48_000)) }
        _ = try tap.append(packet(0.2, rate: 48_000))
        for (from, to) in [(live, takes), (live.deletingLastPathComponent().appendingPathComponent("capture"), journals)] {
            for file in try files.contentsOfDirectory(at: from, includingPropertiesForKeys: nil) {
                try files.copyItem(at: file, to: to.appendingPathComponent(file.lastPathComponent))
            }
        }
        precondition((try? AVAudioFile(forReading: takes.appendingPathComponent(name))) == nil, "The killed m4a must be unreadable")
        for _ in 0..<2 { // A second crash before the note is saved changes nothing.
            let found = await ask("recover")["recordings"] as! [[String: Any]]
            precondition(found.count == 2 && Set(found.map { $0["name"] as! String }) == [name, short], "\(found)")
            let seconds = found.first { $0["name"] as? String == name }!["duration"] as! Double
            precondition(seconds > 7.5 && seconds < 8.3, "\(seconds)")
        }
        _ = await ask("commit", short)
        let file = try AVAudioFile(forReading: takes.appendingPathComponent(name))
        let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: sound)
        precondition(CapturePacket(sound)!.samples.contains { abs($0) > 0.1 })
        // A take that cannot be read now is kept, and the user is told. An empty one is not worth a word.
        let broken = journals.appendingPathComponent(UUID().uuidString + ".aac")
        let blank = journals.appendingPathComponent(UUID().uuidString + ".aac")
        try Data(repeating: 7, count: 5_000).write(to: broken)
        try Data().write(to: blank)
        let mixed = await ask("recover")
        precondition(mixed["failed"] as? Int == 1 && (mixed["recordings"] as! [[String: Any]]).count == 1)
        precondition(files.fileExists(atPath: broken.path) && !files.fileExists(atPath: blank.path))
        // A take that is running in another copy of the app holds its lock.
        precondition(RecordingJournal.interrupted(in: live).isEmpty, "A running take was taken for a lost one")
        let other = journals.appendingPathComponent(UUID().uuidString + ".aac")
        try files.copyItem(at: journals.appendingPathComponent((name as NSString).deletingPathExtension + ".aac"), to: other)
        let lock = open(other.path, O_RDONLY)
        precondition(flock(lock, LOCK_EX | LOCK_NB) == 0)
        let locked = await ask("recover")["recordings"] as! [[String: Any]]
        precondition(locked.count == 1)
        close(lock)
        let free = await ask("recover")["recordings"] as! [[String: Any]]
        precondition(free.count == 2)
        try files.removeItem(at: other)
        try files.removeItem(at: broken)
        _ = await ask("commit", name)
        let left = await ask("recover")["recordings"] as! [[String: Any]]
        precondition(left.isEmpty && files.fileExists(atPath: takes.appendingPathComponent(name).path))
        try writer.finish()
        try tap.finish()
    }
}
