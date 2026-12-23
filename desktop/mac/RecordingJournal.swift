import AVFoundation
import Foundation

/// An m4a can be opened only after it was closed. While a take runs, the same sound also goes to a file that
/// stays readable at every byte (AAC in ADTS frames). A saved take deletes it. When the app was killed or the
/// battery died, the next launch rebuilds the take from it.
///
/// The iPhone app and the Mac app compile the same file. `make check` compares the two copies.
final class RecordingJournal {
    struct Take: Sendable {
        let url: URL
        let duration: Double
        let date: Date
    }

    private var file: AVAudioFile?

    /// Next to the recordings, not among them: backup and playback only ever see finished files.
    static func folder(for recordings: URL) -> URL {
        recordings.deletingLastPathComponent().appendingPathComponent("capture", isDirectory: true)
    }

    private static func url(for take: URL) -> URL {
        folder(for: take.deletingLastPathComponent())
            .appendingPathComponent(take.deletingPathExtension().lastPathComponent + ".aac")
    }

    /// nil when the journal cannot be written. The take itself goes on without it.
    init?(take: URL, sampleRate: Double) {
        let url = Self.url(for: take)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            file = try Self.writer(url, sampleRate: sampleRate)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    private static func writer(_ url: URL, sampleRate: Double) throws -> AVAudioFile {
        try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: min(96_000, Int(sampleRate * 2))
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        do { try file?.write(from: buffer) } catch { file = nil }
    }

    func close() { file = nil }

    /// Call once the take is in a note, or the user threw it away.
    static func remove(for take: URL) {
        try? FileManager.default.removeItem(at: url(for: take))
    }

    static func duration(of url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0, file.processingFormat.sampleRate > 0
        else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Makes `take` playable from its journal and returns the length. A take that was closed properly stays as it is.
    static func restore(_ take: URL) -> Double? {
        if let duration = duration(of: take) { return duration }
        let rebuilt = folder(for: take.deletingLastPathComponent())
            .appendingPathComponent(take.deletingPathExtension().lastPathComponent + ".m4a")
        defer { try? FileManager.default.removeItem(at: rebuilt) }
        do {
            let source = try AVAudioFile(forReading: url(for: take))
            let format = source.processingFormat
            var target: AVAudioFile? = try writer(rebuilt, sampleRate: format.sampleRate)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return nil }
            while source.framePosition < source.length {
                // The last frame may be cut in the middle. Keep everything before it.
                do { try source.read(into: buffer) } catch { break }
                guard buffer.frameLength > 0 else { break }
                try target?.write(from: buffer)
            }
            target = nil
            guard let duration = duration(of: rebuilt), duration >= 0.3 else { return nil }
            _ = try FileManager.default.replaceItemAt(take, withItemAt: rebuilt)
            return duration
        } catch { return nil }
    }

    /// Every take that was cut off, oldest first. Its journal stays until `remove(for:)`, so a second crash
    /// before the note is saved loses nothing either.
    static func interrupted(in recordings: URL, except active: URL? = nil) -> [Take] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(for: recordings),
            includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "aac" }.compactMap { file -> Take? in
            let take = recordings.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".m4a")
            guard take.lastPathComponent != active?.lastPathComponent else { return nil }
            let date = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
            guard let duration = restore(take) else {
                try? FileManager.default.removeItem(at: file)
                try? FileManager.default.removeItem(at: take)
                return nil
            }
            return Take(url: take, duration: duration, date: date)
        }.sorted { $0.date < $1.date }
    }
}
