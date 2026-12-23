import AVFoundation
import Foundation

@MainActor
final class Audio {
    private let folder: URL
    private var unsaved: URL?
    private var capture: LiveCapture?
    private var player: AVAudioPlayer?
    private let transcriber = LocalTranscriber()
    private var permissionRequest: UUID?
    private var transitioning = false
    // An opaque, short-lived picker key maps to a hardware UID in native memory only.
    private var inputChoices: [String: AudioInput] = [:]
    private var preferredInput: AudioInput?
    var finalizing: Bool { transitioning || unsaved != nil }
    var busy: Bool { capture != nil || permissionRequest != nil || finalizing }
    var needsPermissionWindow: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined || transcriber.needsAuthorization
    }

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

    func cancel() async {
        permissionRequest = nil
        player?.stop()
        player = nil
        if let take = capture {
            capture = nil
            await take.discard()
        }
    }

    func status(name: String?, complete: @escaping ([String: Any]) -> Void) {
        guard let take = capture, name == take.url.lastPathComponent else {
            return complete(["error": "활성 녹음을 찾을 수 없어요."])
        }
        Task {
            let status = await take.status()
            guard capture === take else { return complete(["error": "녹음이 끝났어요."]) }
            complete(["ok": true, "session": take.url.lastPathComponent, "duration": status.duration,
                      "paused": status.paused, "levels": status.levels, "weak": status.weak,
                      "text": String(status.text.suffix(240)), "preview": status.preview,
                      "interrupted": status.interrupted])
        }
    }

    func handle(action: String, name: String?, complete: @escaping ([String: Any]) -> Void) {
        let ok: [String: Any] = ["ok": true]
        func error(_ message: String) { complete(["ok": false, "error": message]) }
        switch action {
        case "inputs":
            let system = AudioInput.systemDefault
            inputChoices.removeAll()
            var choices = [["key": "default", "name": "시스템 기본값 · " + (system?.name ?? "입력 없음")]]
            var selected = preferredInput == nil ? "default" : ""
            for device in AudioInput.available() {
                let key = UUID().uuidString
                inputChoices[key] = device
                if device.uid == preferredInput?.uid { selected = key }
                choices.append(["key": key, "name": device.name])
            }
            complete(["ok": true, "inputs": choices, "selected": selected])
        case "selectInput":
            if name == "default" {
                preferredInput = nil
            } else if let name, let input = inputChoices[name] {
                preferredInput = input
            } else {
                return error("마이크를 다시 선택하세요.")
            }
            inputChoices.removeAll()
            complete(["ok": true, "name": preferredInput?.name ?? "시스템 기본값"])
        case "start":
            guard !busy else { return error("이미 녹음 중이에요.") }
            player?.stop()
            let request = UUID()
            let selectedUID = preferredInput?.uid
            permissionRequest = request
            Task {
                defer { if request == permissionRequest { permissionRequest = nil } }
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard request == permissionRequest else { return error("녹음을 취소했어요.") }
                guard granted else {
                    return complete(["ok": false, "code": "micDenied", "error": "시스템 설정 → 개인정보 보호 및 보안 → 마이크에서 Teum을 허용하세요."])
                }
                guard selectedUID != nil || AVCaptureDevice.default(for: .audio) != nil else {
                    return complete(["ok": false, "code": "input", "error": "연결된 마이크가 없어요. 사운드 입력 장치를 확인하세요."])
                }
                // Transcription is optional. Refusing Speech never prevents local recording.
                let allowed = await transcriber.requestAccess()
                guard request == permissionRequest else { return error("녹음을 취소했어요.") }
                let url = folder.appendingPathComponent(UUID().uuidString + ".m4a")
                let take = LiveCapture(url: url)
                do {
                    try await take.start(speechAllowed: allowed, selectedUID: selectedUID)
                    let status = await take.status()
                    guard request == permissionRequest else {
                        await take.discard()
                        return error("녹음을 취소했어요.")
                    }
                    capture = take
                    complete(["ok": true, "session": url.lastPathComponent, "preview": status.preview,
                              "inputName": status.source?.name ?? "시스템 입력",
                              "macBookMic": status.source?.isMacBookMicrophone == true])
                } catch CocoaError.fileNoSuchFile {
                    await take.discard()
                    complete(["ok": false, "code": "inputMissing", "error": "선택한 마이크가 연결되어 있지 않아요. 다른 입력을 선택하세요."])
                } catch {
                    await take.discard()
                    complete(["ok": false, "code": "input", "error": "마이크가 시작되지 않았어요. 시스템 설정 → 사운드 → 입력에서 장치를 확인하세요."])
                }
            }
        case "pause", "resume", "stop":
            guard !transitioning, let take = capture, name == take.url.lastPathComponent else {
                return error("진행 중인 녹음을 확인하세요.")
            }
            transitioning = true
            Task {
                defer { transitioning = false }
                if action != "stop" {
                    do {
                        try await take.setPaused(action == "pause")
                        let status = await take.status()
                        complete(["ok": true, "paused": status.paused, "duration": status.duration])
                    } catch {
                        complete(["ok": false, "error": "입력 장치를 확인한 뒤 다시 시도하거나 녹음을 저장하세요."])
                    }
                    return
                }
                do {
                    let result = try await take.stop()
                    capture = nil
                    unsaved = take.url
                    complete(["ok": true, "name": take.url.lastPathComponent, "duration": result.duration,
                              "silent": result.silent, "interrupted": result.interrupted,
                              "preview": result.preview, "text": result.text,
                              "macBookMic": result.source?.isMacBookMicrophone == true])
                } catch {
                    capture = nil
                    // The lid switch can make a built-in microphone deliver no samples at all.
                    let result = await take.status()
                    if result.duration == 0, result.source?.isMacBookMicrophone == true {
                        return complete(["ok": false, "code": "noMacBookInput", "error": "내장 마이크에 소리가 없어요. 덮개를 열거나 다른 입력을 선택하세요."])
                    }
                    // Keep any recorded bytes if the encoder could not finalize the file.
                    complete(["ok": false, "code": "input", "error": "녹음을 완료하지 못했어요. 입력 장치와 저장 공간을 확인하세요."])
                }
            }
        case "commit":
            // The note now owns the file. Until here a crash can still bring the take back.
            if let name, let file = safeFile(name) { RecordingJournal.remove(for: file) }
            if let name, name == unsaved?.lastPathComponent { unsaved = nil }
            complete(ok)
        case "recover":
            // After a crash, a forced quit or a power cut: the takes that never reached a note.
            let journals = RecordingJournal.interrupted(in: folder)
            guard !journals.isEmpty else { return complete(["ok": true, "recordings": [], "failed": 0]) }
            Task {
                let (takes, failed) = await Task.detached { [folder] in RecordingJournal.rebuild(journals, into: folder) }.value
                complete(["ok": true, "failed": failed, "recordings": takes.map {
                    ["name": $0.url.lastPathComponent, "duration": $0.duration,
                     "date": Int64($0.date.timeIntervalSince1970 * 1000)] as [String: Any]
                }])
            }
        case "stopPlayback":
            player?.stop()
            complete(ok)
        case "cancel":
            if let name {
                guard let file = unsaved, name == file.lastPathComponent else {
                    return error("작성 중인 녹음만 버릴 수 있어요.")
                }
                player?.stop()
                do { try FileManager.default.removeItem(at: file) }
                catch { return complete(["ok": false, "error": "녹음을 지우지 못했어요."]) }
                RecordingJournal.remove(for: file)
                unsaved = nil
                complete(ok)
            } else {
                guard !finalizing else { return error("녹음 저장 중이에요.") }
                Task { await cancel(); complete(ok) }
            }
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
