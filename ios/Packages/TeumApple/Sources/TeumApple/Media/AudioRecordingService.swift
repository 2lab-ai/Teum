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
        @MainActor @Published public var audioLevel: Float = 0
        @MainActor @Published public var isPermissionGranted = false

        // MARK: - Computed Properties

        @MainActor
        public var isRecording: Bool {
            lease.owner == .recording && !lease.closing && (state == .recording || state == .paused)
        }

        public var recordingURL: URL? {
            recorderLock.withLock { audioRecorder?.url }
        }

        // MARK: - Private Properties

        // Thread-safe access using locks for audio components

        @MainActor private var lease = AudioSessionLease()
        @MainActor private var playbackCleanup: Task<Void, Never>?
        @MainActor private var playbackStart: Task<Void, Error>?
        private let recorderLock = NSLock()
        private var audioRecorder: AVAudioRecorder?
        private var audioPlayer: AVAudioPlayer?
        private var recordingSession: AVAudioSession
        private var recordingTimer: Timer?
        private var playbackTimer: Timer?
        private var levelTimer: DispatchSourceTimer?
        private let levelTimerQueue = DispatchQueue(label: "com.mono.audio.levelTimer", qos: .userInteractive)

        // Enhanced duration tracking
        private var recordingStartTime: Date?
        private var pausedDuration: TimeInterval = 0
        private var lastPauseTime: Date?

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
            recordingTimer?.invalidate()
            playbackTimer?.invalidate()
            levelTimer?.cancel()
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
                try await activateSession(recording: true)
                let recorder = try await Task.detached(priority: .userInitiated) { [self] in
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 44100,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ]
                    let recorder = try AVAudioRecorder(url: url, settings: settings)
                    recorder.delegate = self
                    recorder.isMeteringEnabled = true
                    guard recorder.prepareToRecord(), recorder.record() else {
                        throw AudioRecordingError.recordingFailed
                    }
                    return recorder
                }.value
                guard recorder.isRecording else { throw AudioRecordingError.recordingFailed }
                recorderLock.withLock { audioRecorder = recorder }
                recordingTime = 0
                recordingStartTime = Date()
                pausedDuration = 0
                lastPauseTime = nil
                wasRecordingBeforeInterruption = false
                state = .recording
                startRecordingTimer()
                startLevelTimer()
            } catch {
                try? FileManager.default.removeItem(at: url)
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
            let url = recorder.url
            recordingTime = actualRecordingDuration
            invalidateRecordingTimers()
            await Task.detached(priority: .userInitiated) { [self] in
                recorderLock.withLock { recorder.stop() }
            }.value
            // A recorder may fail after start (for example when the disk fills up).
            // A nonempty file with decodable samples is required before reporting success.
            let duration = await Task.detached(priority: .userInitiated) { () -> TimeInterval? in
                guard let audio = try? AVAudioFile(forReading: url), audio.length > 0,
                      audio.processingFormat.sampleRate > 0 else { return nil }
                return Double(audio.length) / audio.processingFormat.sampleRate
            }.value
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
            recorderLock.withLock {
                audioRecorder?.delegate = nil
                audioRecorder = nil
            }
            wasRecordingBeforeInterruption = false
            lastPauseTime = nil
            recordingStartTime = nil
            await restoreAudioSessionAsync()
            endBackgroundTask()
            lease.release(.recording)
            state = .idle
        }

        @MainActor
        public func pauseRecording() {
            guard isRecording, state == .recording else { return }
            recorderLock.withLock { audioRecorder?.pause() }
            recordingTime = actualRecordingDuration
            invalidateRecordingTimers()
            lastPauseTime = Date()
            state = .paused
        }

        @MainActor
        public func resumeRecording() {
            guard isRecording, state == .paused else { return }
            // The system can deny resumption during another interruption. Leave
            // the take paused and stoppable rather than advancing a false timer.
            guard recorderLock.withLock({ audioRecorder?.record() == true }) else { return }
            if let pauseTime = lastPauseTime {
                pausedDuration += Date().timeIntervalSince(pauseTime)
                lastPauseTime = nil
            }
            startRecordingTimer()
            startLevelTimer()
            state = .recording
        }

        // MARK: - Duration Management

        @MainActor
        public var actualRecordingDuration: TimeInterval {
            guard let startTime = recordingStartTime else { return 0 }

            let totalElapsed = Date().timeIntervalSince(startTime)

            // If currently paused, add current pause duration
            if state == .paused, let pauseTime = lastPauseTime {
                return totalElapsed - pausedDuration - Date().timeIntervalSince(pauseTime)
            }

            return totalElapsed - pausedDuration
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
            recordingTimer?.invalidate()
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard isRecording, state == .recording else { return }
                    recordingTime = actualRecordingDuration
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
        private func startLevelTimer() {
            // Cancel any existing timer
            levelTimer?.cancel()

            // Create a new dispatch source timer that runs on background queue
            let timer = DispatchSource.makeTimerSource(queue: levelTimerQueue)
            levelTimer = timer

            // Configure timer to fire every 50ms
            timer.schedule(deadline: .now(), repeating: .milliseconds(50))

            // Set the event handler
            timer.setEventHandler { [weak self] in
                guard let self else { return }

                // Update meters in background
                let level = recorderLock.withLock {
                    self.audioRecorder?.updateMeters()
                    return self.audioRecorder?.averagePower(forChannel: 0) ?? -160
                }

                Task { @MainActor in
                    guard self.isRecording, self.state == .recording else { return }
                    self.audioLevel = level
                }
            }

            // Start the timer
            timer.resume()
        }

        @MainActor
        private func invalidateRecordingTimers() {
            recordingTimer?.invalidate()
            recordingTimer = nil

            // Cancel dispatch source timer
            levelTimer?.cancel()
            levelTimer = nil
            audioLevel = 0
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

    // MARK: - AVAudioRecorderDelegate

    extension AudioRecordingService: AVAudioRecorderDelegate {
        public nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
            if !flag { abortCapture(recorder) }
        }

        public nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error _: Error?) {
            abortCapture(recorder)
        }

        private func abortCapture(_ recorder: AVAudioRecorder) {
            Task { @MainActor [self] in
                // Ignore callbacks belonging to a prior take, or to a stop
                // already validating the file and completing its normal save.
                guard !lease.closing, recorderLock.withLock({ audioRecorder === recorder }) else { return }
                recorder.stop()
                await finishCapture()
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
