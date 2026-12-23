import AVFoundation
import Foundation

/// An m4a can be opened only after it was closed. While a take runs, the same sound also goes to a file that
/// stays readable at every byte (AAC in ADTS frames). Once a note owns the take, that file is deleted. When the
/// app was killed or the phone shut down, the next launch rebuilds the take from it. A sudden power cut can still
/// cost the last seconds, which the system had not written to the disk yet.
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
            // Hidden until it is locked, so no other copy of the app can take it for a lost take meanwhile.
            let hidden = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent)
            defer { try? FileManager.default.removeItem(at: hidden) }
            file = try Self.writer(hidden, sampleRate: sampleRate)
            guard Self.owners.claim(url, at: hidden, recording: true) else { throw CocoaError(.fileLocking) }
            try FileManager.default.moveItem(at: hidden, to: url)
        } catch {
            file = nil
            Self.remove(for: take)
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
        let url = url(for: take)
        try? FileManager.default.removeItem(at: url)
        owners.release(url)
    }

    static func duration(of url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0, file.processingFormat.sampleRate > 0
        else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Makes `take` playable from its journal and returns the length. A take that was closed properly stays as it is.
    static func restore(_ take: URL) throws -> Double {
        if let duration = duration(of: take) { return duration }
        let rebuilt = folder(for: take.deletingLastPathComponent())
            .appendingPathComponent(take.deletingPathExtension().lastPathComponent + ".m4a")
        defer { try? FileManager.default.removeItem(at: rebuilt) }
        let source = try AVAudioFile(forReading: url(for: take))
        let format = source.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { throw CocoaError(.fileReadUnknown) }
        var target: AVAudioFile? = try writer(rebuilt, sampleRate: format.sampleRate)
        while source.framePosition < source.length {
            // The last frame may be cut in the middle. Keep everything before it.
            do { try source.read(into: buffer) } catch { break }
            guard buffer.frameLength > 0 else { break }
            try target?.write(from: buffer)
        }
        target = nil
        guard let duration = duration(of: rebuilt) else { throw CocoaError(.fileReadCorruptFile) }
        _ = try FileManager.default.replaceItemAt(take, withItemAt: rebuilt)
        return duration
    }

    /// The journals of takes that were cut off. Never one that is being recorded, here or in another copy of the app.
    static func interrupted(in recordings: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(for: recordings),
            includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        return files.filter { $0.pathExtension == "aac" && owners.claim($0, recording: false) }
    }

    /// Rebuilds the takes, oldest first. A journal stays until `remove(for:)`, so a second crash before the note is
    /// saved loses nothing either. `failed` counts the takes that could not be rebuilt now. They stay for the next launch.
    static func rebuild(_ journals: [URL], into recordings: URL) -> (takes: [Take], failed: Int) {
        var takes = [Take](), failed = 0
        for journal in journals {
            let take = recordings.appendingPathComponent(journal.deletingPathExtension().lastPathComponent + ".m4a")
            let values = try? journal.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
            // Cut off before the first sound was written.
            let empty = (values?.fileSize ?? 0) < 256 && duration(of: take) == nil
            guard !empty, let seconds = try? restore(take) else {
                if empty {
                    try? FileManager.default.removeItem(at: take)
                    remove(for: take)
                } else { failed += 1 }
                continue
            }
            takes.append(Take(url: take, duration: seconds, date: values?.creationDate ?? Date()))
        }
        return (takes.sorted { $0.date < $1.date }, failed)
    }

    private static let owners = Owners()

    /// Which journals this process uses. On the Mac a lock on the file also tells a second copy of the app,
    /// and the system drops that lock when the process dies.
    private final class Owners: @unchecked Sendable {
        private let guardian = NSLock()
        private var held = [String: (recording: Bool, lock: Int32)]()

        func claim(_ url: URL, at place: URL? = nil, recording: Bool) -> Bool {
            guardian.withLock {
                let key = url.resolvingSymlinksInPath().path
                if let owner = held[key] { return owner.recording == recording }
                var lock: Int32 = -1
                #if os(macOS)
                lock = open(place?.path ?? key, O_RDONLY | O_CLOEXEC)
                guard lock >= 0 else { return false }
                guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
                    Darwin.close(lock)
                    return false
                }
                #endif
                held[key] = (recording, lock)
                return true
            }
        }

        func release(_ url: URL) {
            guardian.withLock {
                guard let owner = held.removeValue(forKey: url.resolvingSymlinksInPath().path), owner.lock >= 0 else { return }
                Darwin.close(owner.lock)
            }
        }
    }
}
