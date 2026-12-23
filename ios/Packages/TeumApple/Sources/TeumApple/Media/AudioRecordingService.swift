// swiftlint:disable file_length
#if os(iOS)
    import AVFoundation
    import Combine
    import TeumCore
    import Foundation
    import os.log
    import SwiftUI
    #if canImport(UIKit)
        import UIKit
    #endif
    #if canImport(AVFAudio)
        import AVFAudio
    #endif

    // MARK: - Audio Recording Service

    // Removed @MainActor from class to allow background operations
    // Only UI-affecting properties will be updated on main thread
    public class AudioRecordingService: NSObject, ObservableObject {
        @MainActor
        public static let shared = AudioRecordingService()

        // MARK: - Performance Logging

        private static let performanceLogger = Logger(subsystem: "com.mono.audio", category: "performance")
        private static let signpostLogger = OSSignposter(subsystem: "com.mono.audio", category: "recording")

        // MARK: - Published Properties

        // These must be updated on MainActor for SwiftUI

        @MainActor @Published public var state: AudioRecordingState = .idle
        @MainActor @Published public var currentRecording: AudioRecordingMetadata?
        @MainActor @Published public var recordingTime: TimeInterval = 0
        @MainActor @Published public var playbackTime: TimeInterval = 0
        @MainActor @Published public private(set) var audioLevel: Float = -160
        @MainActor @Published public private(set) var lowInput = false
        @MainActor @Published public private(set) var captureEnded = false
        @MainActor public private(set) var savedPreview = ""
        @MainActor @Published public var isPermissionGranted = false

        // MARK: - Computed Properties

        @MainActor
        public var isRecording: Bool {
            lease.owner == .recording && !lease.closing && (state == .recording || state == .paused)
        }

        public var recordingURL: URL? {
            recorderLock.withLock { audioRecorder?.writer.url }
        }

        // MARK: - Private Properties

        // Thread-safe access using locks for audio components

        @MainActor private var lease = AudioSessionLease()
        @MainActor private var playbackCleanup: Task<Void, Never>?
        @MainActor private var playbackStart: Task<Void, Error>?
        private let recorderLock = NSLock()
        private var audioRecorder: MicrophoneCapture?
        private var audioPlayer: AVAudioPlayer?
        private var recordingSession: AVAudioSession
        private var recordingTimer: Task<Void, Never>?
        private var playbackTimer: Timer?
        // Session state management
        private var previousAudioCategory: AVAudioSession.Category?
        private var previousAudioMode: AVAudioSession.Mode?
        private var previousAudioOptions: AVAudioSession.CategoryOptions = []
        private var isSessionActive = false

        // Background handling
        #if os(iOS) && !EXTENSION
            private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
        #endif
        private var wasRecordingBeforeInterruption = false

        public let recordingsDirectory: URL
        private let metadataKey = "audioRecordingMetadata"
        private let userDefaults = UserDefaults.standard

        // MARK: - Initialization

        override public init() {
            recordingSession = AVAudioSession.sharedInstance()

            recordingsDirectory = StorageLocation.recordings()

            super.init()

            createRecordingsDirectory()
            checkPermission()
            setupNotifications()
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
            // Clean up timers
            recordingTimer?.cancel()
            playbackTimer?.invalidate()
        }

        // MARK: - Directory Management

        private func createRecordingsDirectory() {
            do {
                try FileManager.default.createDirectory(at: recordingsDirectory, withIntermediateDirectories: true)
            } catch {}
        }

        // MARK: - Setup

        private func setupNotifications() {
            // Audio session interruption handling
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleAudioSessionInterruption),
                name: AVAudioSession.interruptionNotification,
                object: recordingSession
            )

            // Audio route change handling
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleAudioRouteChange),
                name: AVAudioSession.routeChangeNotification,
                object: recordingSession
            )

            // App lifecycle notifications
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleAppWillResignActive),
                name: UIApplication.willResignActiveNotification,
                object: nil
            )

            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleAppDidBecomeActive),
                name: UIApplication.didBecomeActiveNotification,
                object: nil
            )
        }

        // MARK: - Permission Handling

        public func checkPermission() {
            Task {
                await checkPermissionAsync()
            }
        }

        private func checkPermissionAsync() async {
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            if MicrophoneCapture.useFixture {
                await MainActor.run { isPermissionGranted = true }
                return
            }
            #endif
            #if os(iOS) && !EXTENSION && canImport(AVFAudio)
                if #available(iOS 17.0, *) {
                    let permission = AVAudioApplication.shared.recordPermission
                    // Only reads the state. The system prompt comes on the first recording
                    // (`requestPermission()`), never at launch (`.prd/01-spec.md` §3.2).
                    await MainActor.run {
                        self.isPermissionGranted = permission == .granted
                    }
                } else {
                    let permission = AVAudioSession.sharedInstance().recordPermission
                    await handlePermissionStatusAsync(permission)
                }
            #else
                // Extensions cannot use AVAudioApplication, so we must use the deprecated API
                #if compiler(>=5.9)
                    #warning("Extensions must use deprecated AVAudioSession API")
                #endif
                await checkPermissionForExtensionAsync()
            #endif
        }

        // Handle permission status for all iOS versions
        private func handlePermissionStatusAsync(_ permission: AVAudioSession.RecordPermission) async {
            await MainActor.run {
                isPermissionGranted = permission == .granted
            }
        }

        // Separate method for extensions to suppress deprecation warnings
        @available(iOS, deprecated: 17.0, message: "Extensions must use AVAudioSession")
        private func checkPermissionForExtensionAsync() async {
            let permission = AVAudioSession.sharedInstance().recordPermission
            await handlePermissionStatusAsync(permission)
        }

        @available(iOS, deprecated: 17.0, message: "Extensions must use AVAudioSession")
        private func requestPermissionForExtension() async -> Bool {
            await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
                    Task { @MainActor in
                        self?.isPermissionGranted = granted
                        continuation.resume(returning: granted)
                    }
                }
            }
        }

        public func requestPermission() async -> Bool {
            #if TEUM_CAPTURE && targetEnvironment(simulator)
            if MicrophoneCapture.useFixture {
                await MainActor.run { isPermissionGranted = true }
                return true
            }
            #endif
            #if os(iOS) && !EXTENSION && canImport(AVFAudio)
                if #available(iOS 17.0, *) {
                    let granted = await AVAudioApplication.requestRecordPermission()
                    await MainActor.run {
                        isPermissionGranted = granted
                    }
                    return granted
                } else {
                    return await withCheckedContinuation { continuation in
                        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
                            Task { @MainActor in
                                self?.isPermissionGranted = granted
                                continuation.resume(returning: granted)
                            }
                        }
                    }
                }
            #else
                // Extensions cannot use AVAudioApplication, so we must use the deprecated API
                #if compiler(>=5.9)
                    #warning("Extensions must use deprecated AVAudioSession API")
                #endif
                return await requestPermissionForExtension()
            #endif
        }

        // MARK: - Recording Methods

        /// Reserve the audio session on the main actor before any suspension.
        /// AVAudioSession activation and the encoder are still prepared off the UI thread.
        @MainActor
        public func startRecording() async throws {
            guard isPermissionGranted else { throw AudioRecordingError.permissionDenied }
            if lease.owner == .playback {
                stopPlayback()
                await playbackCleanup?.value
            }
            guard lease.acquire(.recording) else { throw AudioRecordingError.recordingFailed }
            let id = Self.signpostLogger.makeSignpostID()
            let interval = Self.signpostLogger.beginInterval("startRecording", id: id)
            defer { Self.signpostLogger.endInterval("startRecording", interval) }
            currentRecording = nil
            let url = recordingsDirectory.appendingPathComponent("recording_\(UUID().uuidString).m4a")
            do {
                #if TEUM_CAPTURE && targetEnvironment(simulator)
                if !MicrophoneCapture.useFixture { try await activateSession(recording: true) }
                #else
                try await activateSession(recording: true)
                #endif
                let recorder = try await Task.detached(priority: .userInitiated) {
                    try MicrophoneCapture(url: url)
                }.value
                guard recorder.isRecording else { throw AudioRecordingError.recordingFailed }
                recorderLock.withLock { audioRecorder = recorder }
                recordingTime = 0
                savedPreview = ""
                lowInput = false
                captureEnded = false
                wasRecordingBeforeInterruption = false
                state = .recording
                SpeechRecognitionService.shared.startRealtimeTranscription(for: recorder.writer)
                startRecordingTimer()
            } catch {
                try? FileManager.default.removeItem(at: url)
                RecordingJournal.remove(for: url)
                await finishCapture()
                throw error
            }
        }

        @MainActor
        public func stopRecording() async throws {
            guard let recorder = recorderLock.withLock({ audioRecorder }),
                  lease.beginClose(.recording) else { throw AudioRecordingError.recordingFailed }
            let id = Self.signpostLogger.makeSignpostID()
            let interval = Self.signpostLogger.beginInterval("stopRecording", id: id)
            defer { Self.signpostLogger.endInterval("stopRecording", interval) }
            let url = recorder.writer.url
            recordingTime = actualRecordingDuration
            invalidateRecordingTimers()
            let speech = SpeechRecognitionService.shared
            savedPreview = speech.preview.text
            speech.stopRealtimeTranscription(for: recorder.writer)
            await Task.detached(priority: .userInitiated) { recorder.stop() }.value
            // A recorder may fail after start (for example when the disk fills up).
            // A nonempty file with decodable samples is required before reporting success.
            // The journal has the sound when the m4a itself could not be closed.
            let duration = await Task.detached(priority: .userInitiated) { try? RecordingJournal.restore(url) }.value
            if let duration {
                recordingTime = duration
                await saveRecordingMetadataAsync(fileURL: url, duration: recordingTime)
            }
            let saved = currentRecording?.fileName == url.lastPathComponent
            await finishCapture()
            guard saved else { throw AudioRecordingError.recordingFailed }
        }

        @MainActor
        private func finishCapture() async {
            if !lease.closing {
                guard lease.beginClose(.recording) else { return }
            }
            invalidateRecordingTimers()
            recorderLock.withLock { audioRecorder = nil }
            wasRecordingBeforeInterruption = false
            lowInput = false
            await restoreAudioSessionAsync()
            endBackgroundTask()
            lease.release(.recording)
            state = .idle
        }

        @MainActor
        public func pauseRecording() {
            guard isRecording, state == .recording, let recorder = recorderLock.withLock({ audioRecorder }) else { return }
            recorder.pause()
            SpeechRecognitionService.shared.stopRealtimeTranscription(for: recorder.writer, pausing: true)
            recordingTime = actualRecordingDuration
            state = .paused
            invalidateRecordingTimers()
        }

        @MainActor
        public func resumeRecording() {
            guard isRecording, state == .paused, let recorder = recorderLock.withLock({ audioRecorder }) else { return }
            // A failed route activation must leave Stop available and the timer frozen.
            do { try recorder.resume() } catch { return }
            SpeechRecognitionService.shared.startRealtimeTranscription(for: recorder.writer, resuming: true)
            lowInput = false
            state = .recording
            startRecordingTimer()
        }

        /// Counting written frames excludes audio-session interruptions, pauses,
        /// and time spent waiting for the microphone or the first buffer.
        @MainActor
        public var actualRecordingDuration: TimeInterval {
            recorderLock.withLock { audioRecorder?.writer.snapshot.elapsed ?? 0 }
        }

        // MARK: - Recordings cut off by a crash

        /// The takes that were still running when the app was killed or the phone shut down, and how many of them
        /// could not be rebuilt yet. Call `keep` for each one that is in a note.
        @MainActor
        public func interruptedRecordings() async -> (takes: [AudioRecordingMetadata], failed: Int) {
            // Listed before the first suspension, so a take that starts meanwhile is never among them.
            let journals = RecordingJournal.interrupted(in: recordingsDirectory)
            guard !journals.isEmpty else { return ([], 0) }
            let folder = recordingsDirectory
            return await Task.detached(priority: .userInitiated) {
                let (takes, failed) = RecordingJournal.rebuild(journals, into: folder)
                return (takes.map { take in
                    let size = (try? FileManager.default.attributesOfItem(atPath: take.url.path))?[.size] as? Int64
                    return AudioRecordingMetadata(id: UUID(), fileName: take.url.lastPathComponent, duration: take.duration,
                                                  fileSize: size ?? 0, createdAt: take.date, fileURL: take.url)
                }, failed)
            }.value
        }

        /// A saved note owns this take now, so the copy for a crash can go.
        public func keep(_ recording: AudioRecordingMetadata) {
            RecordingJournal.remove(for: audioFileURL(for: recording))
        }

        // MARK: - File Management

        public func getAllRecordings() -> [AudioRecordingMetadata] {
            loadAllMetadata()
        }

        public func cleanupOldRecordings(olderThan days: Int = 30) {
            Task.detached(priority: .background) { [weak self] in
                guard let self else { return }

                let cutoffDate = Date().addingTimeInterval(-TimeInterval(days * 24 * 60 * 60))
                let allMetadata = loadAllMetadata()

                for metadata in allMetadata where metadata.createdAt < cutoffDate {
                    // Delete old file
                    let fileURL = self.recordingsDirectory.appendingPathComponent(metadata.fileName)
                    try? FileManager.default.removeItem(at: fileURL)
                }

                // Update metadata
                let remainingMetadata = allMetadata.filter { $0.createdAt >= cutoffDate }
                saveAllMetadataInBackground(remainingMetadata)

                MonoLogger.audio.info("Cleaned up \(allMetadata.count - remainingMetadata.count) old recordings")
            }
        }

        public func totalRecordingSize() -> Int64 {
            let allMetadata = loadAllMetadata()
            return allMetadata.reduce(0) { $0 + $1.fileSize }
        }

        public func deleteRecording(metadata: AudioRecordingMetadata) {
            Task.detached(priority: .background) { [weak self] in
                guard let self else { return }

                // Delete file in background
                let fileURL = recordingsDirectory.appendingPathComponent(metadata.fileName)
                try? FileManager.default.removeItem(at: fileURL)

                // Update metadata in background
                var allMetadata = loadAllMetadata()
                allMetadata.removeAll { $0.id == metadata.id }
                saveAllMetadataInBackground(allMetadata)
            }
        }

        // MARK: - Playback Methods

        @MainActor
        public func startPlayback(metadata: AudioRecordingMetadata) async throws {
            let fileURL = recordingsDirectory.appendingPathComponent(metadata.fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw AudioRecordingError.invalidURL
            }
            if lease.owner == .playback {
                if !lease.closing, currentRecording?.fileName == metadata.fileName, state == .paused {
                    resumePlayback()
                    guard state == .playing else { throw AudioRecordingError.playbackFailed }
                    return
                }
                stopPlayback()
                await playbackCleanup?.value
            }
            try Task.checkCancellation()
            guard lease.acquire(.playback) else { throw AudioRecordingError.playbackFailed }
            currentRecording = metadata
            let preparation = Task { @MainActor [self] in
                try await activateSession(recording: false)
                let player = try await Task.detached(priority: .userInitiated) {
                    let player = try AVAudioPlayer(contentsOf: fileURL)
                    guard player.prepareToPlay() else { throw AudioRecordingError.playbackFailed }
                    return player
                }.value
                try Task.checkCancellation()
                player.delegate = self
                guard player.play() else { throw AudioRecordingError.playbackFailed }
                audioPlayer = player
                playbackTime = 0
                state = .playing
                startPlaybackTimer()
            }
            playbackStart = preparation
            do {
                try await preparation.value
            } catch {
                if !preparation.isCancelled { stopPlayback() }
                throw error
            }
        }

        @MainActor
        public func stopPlayback() {
            guard lease.beginClose(.playback) else { return }
            let pending = playbackStart
            pending?.cancel()
            playbackStart = nil
            audioPlayer?.delegate = nil
            audioPlayer?.stop()
            audioPlayer = nil
            playbackTimer?.invalidate()
            playbackTimer = nil
            playbackTime = 0
            currentRecording = nil
            state = .idle
            playbackCleanup = Task { @MainActor [self] in
                _ = await pending?.result
                await restoreAudioSessionAsync()
                lease.release(.playback)
                playbackCleanup = nil
            }
        }

        @MainActor
        public func pausePlayback() {
            guard state == .playing, let audioPlayer else { return }
            audioPlayer.pause()
            playbackTimer?.invalidate()
            state = .paused
        }

        @MainActor
        public func resumePlayback() {
            guard state == .paused, let audioPlayer, audioPlayer.play() else { return }
            startPlaybackTimer()
            state = .playing
        }

        @MainActor
        public func seekPlayback(to time: TimeInterval) {
            guard let audioPlayer else { return }
            audioPlayer.currentTime = time
            playbackTime = time
        }

        // MARK: - Timer Management

        @MainActor
        private func startRecordingTimer() {
            recordingTimer?.cancel()
            guard let recorder = recorderLock.withLock({ audioRecorder }) else { return }
            recordingTimer = Task { @MainActor [weak self, weak recorder] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                    guard let self, let recorder, isRecording, state == .recording,
                          recorderLock.withLock({ self.audioRecorder === recorder }) else { return }
                    let sample = recorder.writer.snapshot
                    if sample.failed || sample.reachedEnd {
                        if !captureEnded { captureEnded = true }
                        return
                    }
                    guard recorder.isRecording else {
                        pauseRecording()
                        return
                    }
                    recordingTime = sample.elapsed
                    audioLevel = sample.level
                    if lowInput != sample.lowInput { lowInput = sample.lowInput }
                }
            }
        }

        @MainActor
        private func startPlaybackTimer() {
            playbackTimer?.invalidate()
            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let player = audioPlayer {
                        playbackTime = player.currentTime
                    }
                }
            }
        }

        @MainActor
        private func invalidateRecordingTimers() {
            recordingTimer?.cancel()
            recordingTimer = nil
            audioLevel = -160
        }

        // MARK: - Metadata Management

        // Async version for background execution
        private func saveRecordingMetadataAsync(fileURL: URL, duration: TimeInterval) async {
            await Task.detached(priority: .background) { [weak self] in
                guard let self else { return }

                let metadataStart = Date()

                do {
                    // Get file attributes in background
                    let attributesStart = Date()
                    let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
                    let fileSize = attributes[.size] as? Int64 ?? 0
                    let attributesDuration = Date().timeIntervalSince(attributesStart) * 1000
                    Self.performanceLogger.debug("💾 [PERF] file attributes took \(attributesDuration, format: .fixed(precision: 2))ms")

                    // Create metadata
                    let metadata = AudioRecordingMetadata(
                        id: UUID(),
                        fileName: fileURL.lastPathComponent,
                        duration: duration,
                        fileSize: fileSize,
                        createdAt: Date(),
                        fileURL: fileURL
                    )

                    // Update current recording on main thread
                    await MainActor.run {
                        self.currentRecording = metadata
                    }

                    // Load existing metadata in background
                    let loadStart = Date()
                    var allMetadata = loadAllMetadata()
                    let loadDuration = Date().timeIntervalSince(loadStart) * 1000
                    Self.performanceLogger.debug("💾 [PERF] loadAllMetadata took \(loadDuration, format: .fixed(precision: 2))ms")

                    allMetadata.append(metadata)

                    // Save metadata in background
                    let saveStart = Date()
                    saveAllMetadataInBackground(allMetadata)
                    let saveDuration = Date().timeIntervalSince(saveStart) * 1000
                    Self.performanceLogger.debug("💾 [PERF] saveAllMetadata took \(saveDuration, format: .fixed(precision: 2))ms")

                    let totalDuration = Date().timeIntervalSince(metadataStart) * 1000
                    Self.performanceLogger.debug("💾 [PERF] Total metadata save: \(totalDuration, format: .fixed(precision: 2))ms")
                } catch {
                    Self.performanceLogger.error("💾 [PERF] saveRecordingMetadata error: \(error.localizedDescription)")
                }
            }.value
        }

        // Legacy synchronous version for compatibility
        private func saveRecordingMetadata(fileURL: URL) {
            Task {
                let duration = await MainActor.run { recordingTime }
                await saveRecordingMetadataAsync(fileURL: fileURL, duration: duration)
            }
        }

        public func loadAllMetadata() -> [AudioRecordingMetadata] {
            guard let data = userDefaults.data(forKey: metadataKey),
                  let metadata = try? JSONDecoder().decode([AudioRecordingMetadata].self, from: data)
            else {
                return []
            }
            return metadata
        }

        // Background-safe version for heavy JSON encoding
        private func saveAllMetadataInBackground(_ metadata: [AudioRecordingMetadata]) {
            do {
                let encodeStart = Date()
                let data = try JSONEncoder().encode(metadata)
                let encodeDuration = Date().timeIntervalSince(encodeStart) * 1000
                Self.performanceLogger.debug("💾 [PERF] JSON encode took \(encodeDuration, format: .fixed(precision: 2))ms for \(metadata.count) items")

                let userDefaultsStart = Date()
                userDefaults.set(data, forKey: metadataKey)
                let userDefaultsDuration = Date().timeIntervalSince(userDefaultsStart) * 1000
                Self.performanceLogger.debug("💾 [PERF] UserDefaults.set took \(userDefaultsDuration, format: .fixed(precision: 2))ms")
            } catch {
                Self.performanceLogger.error("💾 [PERF] saveAllMetadata error: \(error.localizedDescription)")
            }
        }

        // Main thread version for compatibility
        private func saveAllMetadata(_ metadata: [AudioRecordingMetadata]) {
            Task.detached(priority: .background) { [weak self] in
                self?.saveAllMetadataInBackground(metadata)
            }
        }

        public func updateTranscription(for recordingId: UUID, transcription: String) {
            Task.detached(priority: .background) { [weak self] in
                guard let self else { return }
                var allMetadata = loadAllMetadata()
                if let index = allMetadata.firstIndex(where: { $0.id == recordingId }) {
                    allMetadata[index].transcription = transcription
                    saveAllMetadataInBackground(allMetadata)
                }
            }
        }

        public func associateWithNote(recordingId: UUID, noteId: UUID) {
            Task.detached(priority: .background) { [weak self] in
                guard let self else { return }
                var allMetadata = loadAllMetadata()
                if let index = allMetadata.firstIndex(where: { $0.id == recordingId }) {
                    allMetadata[index].noteId = noteId
                    saveAllMetadataInBackground(allMetadata)
                }
            }
        }

        // MARK: - Audio File URL

        public func audioFileURL(for metadata: AudioRecordingMetadata) -> URL {
            recordingsDirectory.appendingPathComponent(metadata.fileName)
        }

        // MARK: - Export Methods

        public func exportRecording(metadata: AudioRecordingMetadata) -> URL? {
            let sourceURL = audioFileURL(for: metadata)
            guard FileManager.default.fileExists(atPath: sourceURL.path) else { return nil }

            let tempDirectory = FileManager.default.temporaryDirectory
            let exportURL = tempDirectory.appendingPathComponent(metadata.fileName)

            try? FileManager.default.removeItem(at: exportURL) // Remove if exists
            try? FileManager.default.copyItem(at: sourceURL, to: exportURL)

            return exportURL
        }

        // MARK: - Audio Session Management

        // AVAudioSession activation and deactivation can block. The main-actor
        // lease ensures a new user waits for the preceding restoration.
        private func activateSession(recording: Bool) async throws {
            previousAudioCategory = recordingSession.category
            previousAudioMode = recordingSession.mode
            previousAudioOptions = recordingSession.categoryOptions
            try recordingSession.setCategory(recording ? .playAndRecord : .playback, mode: .default,
                                             options: recording ? [.defaultToSpeaker, .allowBluetooth] : [])
            try recordingSession.setActive(true)
            isSessionActive = true
        }

        private func restoreAudioSessionAsync() async {
            if isSessionActive {
                try? recordingSession.setActive(false, options: .notifyOthersOnDeactivation)
                isSessionActive = false
            }
            if let category = previousAudioCategory, let mode = previousAudioMode {
                try? recordingSession.setCategory(category, mode: mode, options: previousAudioOptions)
            }
            previousAudioCategory = nil
            previousAudioMode = nil
            previousAudioOptions = []
        }

        // MARK: - Background Task Management

        @MainActor
        private func beginBackgroundTask() {
            #if os(iOS) && !EXTENSION
                guard backgroundTaskIdentifier == .invalid else { return }

                backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask { [weak self] in
                    Task { @MainActor in
                        self?.endBackgroundTask()
                    }
                }
            #endif
        }

        @MainActor
        private func endBackgroundTask() {
            #if os(iOS) && !EXTENSION
                guard backgroundTaskIdentifier != .invalid else { return }

                UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
                backgroundTaskIdentifier = .invalid
            #endif
        }

        // MARK: - Notification Handlers

        @objc private func handleAudioSessionInterruption(_ notification: Notification) {
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue)
            else {
                return
            }

            switch type {
            case .began:
                // Interruption began (phone call, alarm, etc.)
                Task { @MainActor in
                    if state == .recording {
                        wasRecordingBeforeInterruption = true
                        pauseRecording()
                    } else if state == .playing {
                        pausePlayback()
                    }
                }

            case .ended:
                // Interruption ended
                let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)

                Task { @MainActor in
                    if options.contains(.shouldResume) {
                        if wasRecordingBeforeInterruption, state == .paused {
                            resumeRecording()
                        }
                    }
                    wasRecordingBeforeInterruption = false
                }

            @unknown default: break
            }
        }

        @objc private func handleAudioRouteChange(_ notification: Notification) {
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
            else {
                return
            }

            switch reason {
            case .oldDeviceUnavailable:
                // Headphones unplugged, etc.
                Task { @MainActor in
                    if state == .playing {
                        pausePlayback()
                    }
                }
            default: break
            }
        }

        @objc private func handleAppWillResignActive(_: Notification) {
            Task { @MainActor in
                if state == .recording {
                    // Begin background task to complete recording
                    beginBackgroundTask()
                }
            }
        }

        @objc private func handleAppDidBecomeActive(_: Notification) {
            Task { @MainActor in
                endBackgroundTask()
                // A route change or interruption can leave the encoder stopped
                // while the app was suspended. Freeze the timer and keep Stop available.
                if isRecording, state == .recording, recorderLock.withLock({ audioRecorder?.isRecording != true }) {
                    pauseRecording()
                }
                await checkPermissionAsync()
            }
        }
    }

    // MARK: - AVAudioPlayerDelegate

    extension AudioRecordingService: AVAudioPlayerDelegate {
        public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully _: Bool) {
            Task { @MainActor in
                if audioPlayer === player { stopPlayback() }
            }
        }

        public nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error _: Error?) {
            Task { @MainActor in
                if audioPlayer === player { stopPlayback() }
            }
        }
    }
#endif // os(iOS)
