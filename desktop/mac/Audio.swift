import AVFoundation
import Foundation

@MainActor
final class Audio {
    private let folder: URL
    private var unsaved: URL?
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private let transcriber = LocalTranscriber()
    private var permissionRequest: UUID?
    var busy: Bool { recorder != nil || permissionRequest != nil }

    init(home: URL) throws {
        folder = home.appendingPathComponent("attachments", isDirectory: true)
        for directory in [home, folder] {
            guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    func cancel() {
        permissionRequest = nil
        if let recording = recorder {
            recording.stop()
            recording.deleteRecording()
            recorder = nil
        }
        player?.stop()
        player = nil
    }

    func handle(action: String, name: String?, complete: @escaping ([String: Any]) -> Void) {
        let ok: [String: Any] = ["ok": true]
        func error(_ message: String) { complete(["ok": false, "error": message]) }
        switch action {
        case "start":
            guard !busy else { return error("이미 녹음 중이에요.") }
            player?.stop()
            let request = UUID()
            permissionRequest = request
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard request == permissionRequest else { return error("녹음을 취소했어요.") }
                permissionRequest = nil
                guard granted else { return error("시스템 설정에서 Teum의 마이크 사용을 허용해 주세요.") }
                let url = folder.appendingPathComponent(UUID().uuidString + ".m4a")
                do {
                    let take = try AVAudioRecorder(url: url, settings: [
                        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000
                    ])
                    guard take.record() else { throw CocoaError(.fileWriteUnknown) }
                    recorder = take
                    complete(ok)
                } catch {
                    try? FileManager.default.removeItem(at: url)
                    complete(["ok": false, "error": "마이크를 시작할 수 없어요."])
                }
            }
        case "stop":
            guard let take = recorder else { return error("녹음 중이 아니에요.") }
            let duration = take.currentTime
            take.stop()
            recorder = nil
            guard duration > 0, (try? AVAudioPlayer(contentsOf: take.url)) != nil else {
                take.deleteRecording()
                return error("녹음을 저장하지 못했어요. 다시 시도해 주세요.")
            }
            unsaved = take.url
            complete(["ok": true, "name": take.url.lastPathComponent, "duration": duration])
        case "commit":
            if let name, name == unsaved?.lastPathComponent { unsaved = nil }
            complete(ok)
        case "stopPlayback":
            player?.stop()
            complete(ok)
        case "cancel":
            if let name {
                guard let file = unsaved, !busy, name == file.lastPathComponent else {
                    return error("작성 중인 녹음만 버릴 수 있어요.")
                }
                player?.stop()
                do { try FileManager.default.removeItem(at: file) }
                catch { return complete(["ok": false, "error": "녹음을 지우지 못했어요."]) }
                unsaved = nil
            } else {
                cancel()
            }
            complete(ok)
        case "transcribe":
            guard let name, let file = safeFile(name) else { return error("녹음을 찾을 수 없어요.") }
            transcriber.transcribe(file, complete: complete)
        case "play":
            guard !busy, let name, let url = safeFile(name),
                  let next = try? AVAudioPlayer(contentsOf: url) else { return error("재생할 녹음을 찾을 수 없어요.") }
            player?.stop()
            player = next
            guard next.play() else { return error("녹음을 재생할 수 없어요.") }
            complete(ok)
        default:
            error("지원하지 않는 동작이에요.")
        }
    }

    private func safeFile(_ name: String) -> URL? {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, UUID(uuidString: String(parts[0])) != nil,
              ["wav", "m4a", "mp3", "aac", "caf", "ogg", "opus", "webm", "mp4", "flac",
               "3gp", "amr", "oga", "aiff", "m4b"].contains(String(parts[1])) else { return nil }
        let url = folder.appendingPathComponent(name)
        guard let flags = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              flags.isSymbolicLink != true, flags.isRegularFile == true else { return nil }
        return url
    }
}
