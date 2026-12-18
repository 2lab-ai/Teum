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
            state == .recording
        }

        public var recordingURL: URL? {
            audioRecorder?.url
        }

        // MARK: - Private Properties

        // Thread-safe access using locks for audio components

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
        private var isSessionActive = false

        // Background handling
        #if os(iOS) && !EXTENSION
            private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
        #endif
        private var wasRecordingBeforeInterruption = false

        public let recordingsDirectory: URL
        private let metadataKey = "audioRecordingMetadata"
        private let userDefaults = UserDefaults.standard

        // MARK: - Constants

        private let audioFormat = AVAudioFormat(settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ])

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

        public func startRecording() async throws {
            let signpostID = Self.signpostLogger.makeSignpostID()
            let signpostState = Self.signpostLogger.beginInterval("startRecording", id: signpostID)
            let overallStart = Date()

            // Check permission on main thread
            let permissionGranted = await MainActor.run { isPermissionGranted }
            guard permissionGranted else {
                Self.signpostLogger.endInterval("startRecording", signpostState)
                throw AudioRecordingError.permissionDenied
            }

            // Prepare file URL and settings in background
            let fileName = "recording_\(Date().timeIntervalSince1970).m4a"
            let fileURL = recordingsDirectory.appendingPathComponent(fileName)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]

            // Move audio session configuration to background task
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                Task.detached(priority: .userInitiated) { [weak self] in
                    guard let self else {
                        continuation.resume(throwing: AudioRecordingError.recordingFailed)
                        return
                    }

                    do {
                        // Save current audio session state
                        previousAudioCategory = recordingSession.category
                        previousAudioMode = recordingSession.mode

                        // Configure audio session (can be done in background)
                        let setCategoryStart = Date()
                        try recordingSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
                        let setCategoryDuration = Date().timeIntervalSince(setCategoryStart) * 1000
                        Self.performanceLogger.debug("🎤 [PERF] setCategory took \(setCategoryDuration, format: .fixed(precision: 2))ms")

                        // Activate session in background (no longer requires main thread)
                        let setActiveStart = Date()
                        try recordingSession.setActive(true)
                        let setActiveDuration = Date().timeIntervalSince(setActiveStart) * 1000
                        Self.performanceLogger.debug("🎤 [PERF] setActive(true) took \(setActiveDuration, format: .fixed(precision: 2))ms")

                        // Update state on main thread after activation
                        await MainActor.run {
                            self.isSessionActive = true
                        }

                        // Create recorder in background
                        let recorderInitStart = Date()
                        recorderLock.lock()
                        defer { self.recorderLock.unlock() }

                        let recorder = try AVAudioRecorder(url: fileURL, settings: settings)
                        recorder.delegate = self
                        recorder.isMeteringEnabled = true
                        audioRecorder = recorder
                        let recorderInitDuration = Date().timeIntervalSince(recorderInitStart) * 1000
                        Self.performanceLogger.debug("🎤 [PERF] AVAudioRecorder init took \(recorderInitDuration, format: .fixed(precision: 2))ms")

                        // Prepare to record
                        let prepareStart = Date()
                        let prepared = recorder.prepareToRecord()
                        let prepareDuration = Date().timeIntervalSince(prepareStart) * 1000
                        Self.performanceLogger.debug("🎤 [PERF] prepareToRecord took \(prepareDuration, format: .fixed(precision: 2))ms")

                        // Start recording
                        let recordStart = Date()
                        let started = recorder.record()
                        let recordDuration = Date().timeIntervalSince(recordStart) * 1000
                        Self.performanceLogger.debug("🎤 [PERF] record() took \(recordDuration, format: .fixed(precision: 2))ms")

                        if !started {
                            throw AudioRecordingError.recordingFailed
                        }

                        // Update UI state on main thread
                        await MainActor.run {
                            self.currentRecording = nil
                            self.state = .recording
                            self.recordingTime = 0
                            self.recordingStartTime = Date()
                            self.pausedDuration = 0
                        }

                        // Start timers on main thread
                        await MainActor.run {
                            self.startRecordingTimer()
                            self.startLevelTimer()
                        }

                        continuation.resume()

                        // Log total duration
                        let totalDuration = Date().timeIntervalSince(overallStart) * 1000
                        Self.performanceLogger.info("🎤 [PERF] ✅ startRecording total: \(totalDuration, format: .fixed(precision: 2))ms")
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }

            Self.signpostLogger.endInterval("startRecording", signpostState)
        }

        public func stopRecording() async throws {
            let signpostID = Self.signpostLogger.makeSignpostID()
            let signpostState = Self.signpostLogger.beginInterval("stopRecording", id: signpostID)
            let overallStart = Date()

            // Capture recording info before stopping
            recorderLock.lock()
            let recordingURL = audioRecorder?.url
            let recorder = audioRecorder
            recorderLock.unlock()

            let recordingDuration = await MainActor.run {
                recordingTime = actualRecordingDuration
                return recordingTime
            }

            // Stop recording and cleanup in background
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                Task.detached(priority: .userInitiated) { [weak self] in
                    guard let self else {
                        continuation.resume()
                        return
                    }

                    // Stop recording
                    let stopStart = Date()
                    recorder?.stop()
                    let stopDuration = Date().timeIntervalSince(stopStart) * 1000
                    Self.performanceLogger.debug("🛑 [PERF] audioRecorder.stop() took \(stopDuration, format: .fixed(precision: 2))ms")

                    // Clear recorder
                    recorderLock.lock()
                    audioRecorder = nil
                    recorderLock.unlock()

                    // Stop timers on main thread
                    await MainActor.run {
                        self.invalidateRecordingTimers()
                        self.state = .idle
                    }

                    // Restore audio session in background
                    let restoreStart = Date()
                    await restoreAudioSessionAsync()
                    let restoreDuration = Date().timeIntervalSince(restoreStart) * 1000
                    Self.performanceLogger.debug("🛑 [PERF] restoreAudioSession took \(restoreDuration, format: .fixed(precision: 2))ms")

                    // End background task if active
                    await MainActor.run {
                        self.endBackgroundTask()
                    }

                    continuation.resume()
                }
            }

            // Save metadata in background
            if let fileURL = recordingURL {
                await saveRecordingMetadataAsync(fileURL: fileURL, duration: recordingDuration)
            }

            // Log total duration
            let totalDuration = Date().timeIntervalSince(overallStart) * 1000
            Self.performanceLogger.info("🛑 [PERF] ✅ stopRecording total: \(totalDuration, format: .fixed(precision: 2))ms")
            Self.signpostLogger.endInterval("stopRecording", signpostState)
        }

        @MainActor
        public func pauseRecording() {
            guard state == .recording else { return }
            recorderLock.lock()
            audioRecorder?.pause()
            recorderLock.unlock()
            recordingTimer?.invalidate()

            // Track pause time for accurate duration
            lastPauseTime = Date()

            state = .paused
        }

        @MainActor
        public func resumeRecording() {
            guard state == .paused else { return }
            recorderLock.lock()
            audioRecorder?.record()
            recorderLock.unlock()

            // Add paused duration
            if let pauseTime = lastPauseTime {
                pausedDuration += Date().timeIntervalSince(pauseTime)
                lastPauseTime = nil
            }

            startRecordingTimer()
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

        public func startPlayback(metadata: AudioRecordingMetadata) throws {
            let fileURL = recordingsDirectory.appendingPathComponent(metadata.fileName)

            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                throw AudioRecordingError.invalidURL
            }

            Task {
                await startPlaybackAsync(fileURL: fileURL, metadata: metadata)
            }
        }

        private func startPlaybackAsync(fileURL: URL, metadata: AudioRecordingMetadata) async {
            do {
                // Save current audio session state
                previousAudioCategory = recordingSession.category
                previousAudioMode = recordingSession.mode

                // Configure audio session for playback (can be in background)
                try recordingSession.setCategory(.playback, mode: .default)

                // Activate session in background
                try recordingSession.setActive(true)

                // Update state on main thread after activation
                await MainActor.run {
                    isSessionActive = true
                }

                // Create player in background
                let player = try AVAudioPlayer(contentsOf: fileURL)
                player.delegate = self
                player.prepareToPlay()

                // Update state and start playback on main thread
                await MainActor.run {
                    self.audioPlayer = player
                    player.play()
                    self.currentRecording = metadata
                    self.state = .playing
                    self.playbackTime = 0
                    self.startPlaybackTimer()
                }
            } catch {
                Self.performanceLogger.error("Playback error: \(error.localizedDescription)")
            }
        }

        @MainActor
        public func stopPlayback() {
            audioPlayer?.stop()
            audioPlayer = nil
            playbackTimer?.invalidate()
            playbackTimer = nil

            Task {
                await restoreAudioSessionAsync()
            }

            state = .idle
            playbackTime = 0
        }

        @MainActor
        public func pausePlayback() {
            guard state == .playing else { return }
            audioPlayer?.pause()
            playbackTimer?.invalidate()
            state = .paused
        }

        @MainActor
        public func resumePlayback() {
            guard state == .paused else { return }
            audioPlayer?.play()
            startPlaybackTimer()
            state = .playing
        }

        @MainActor
        public func seekPlayback(to time: TimeInterval) {
            audioPlayer?.currentTime = time
            playbackTime = time
        }

        // MARK: - Timer Management

        @MainActor
        private func startRecordingTimer() {
            recordingTimer?.invalidate()
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard state == .recording else { return }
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
                recorderLock.lock()
                let recorder = audioRecorder
                recorderLock.unlock()

                recorder?.updateMeters()
                let level = recorder?.averagePower(forChannel: 0) ?? -160

                // Only update the published property on main thread
                Task { @MainActor in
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
        }

        @MainActor
        private func invalidateAllTimers() {
            recordingTimer?.invalidate()
            playbackTimer?.invalidate()
            recordingTimer = nil
            playbackTimer = nil

            // Cancel dispatch source timer
            levelTimer?.cancel()
            levelTimer = nil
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

        // Async version for background execution
        private func restoreAudioSessionAsync() async {
            do {
                let isActive = await MainActor.run { isSessionActive }
                if isActive {
                    let setInactiveStart = Date()
                    // Deactivate session in background
                    try recordingSession.setActive(false)
                    let setInactiveDuration = Date().timeIntervalSince(setInactiveStart) * 1000
                    Self.performanceLogger.debug("🔇 [PERF] setActive(false) took \(setInactiveDuration, format: .fixed(precision: 2))ms")

                    // Update state on main thread after deactivation
                    await MainActor.run {
                        isSessionActive = false
                    }
                }

                // Restore previous category if available (can be done in background)
                if let category = previousAudioCategory,
                   let mode = previousAudioMode
                {
                    let restoreCategoryStart = Date()
                    try recordingSession.setCategory(category, mode: mode)
                    let restoreCategoryDuration = Date().timeIntervalSince(restoreCategoryStart) * 1000
                    Self.performanceLogger.debug("🔇 [PERF] restore category took \(restoreCategoryDuration, format: .fixed(precision: 2))ms")
                }
            } catch {
                Self.performanceLogger.error("🔇 [PERF] restoreAudioSession error: \(error.localizedDescription)")
            }
        }

        // Synchronous version for compatibility
        private func restoreAudioSession() {
            Task {
                await restoreAudioSessionAsync()
            }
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
                guard let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt else { return }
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
            // Check audio session state and update UI
            Task {
                await checkPermissionAsync()
            }
        }
    }

    // MARK: - AVAudioRecorderDelegate

    extension AudioRecordingService: AVAudioRecorderDelegate {
        public nonisolated func audioRecorderDidFinishRecording(_: AVAudioRecorder, successfully flag: Bool) {
            if !flag {
                Task { @MainActor in
                    state = .idle
                }
            }
        }

        public nonisolated func audioRecorderEncodeErrorDidOccur(_: AVAudioRecorder, error _: Error?) {
            Task { @MainActor in
                state = .idle
            }
        }
    }

    // MARK: - AVAudioPlayerDelegate

    extension AudioRecordingService: AVAudioPlayerDelegate {
        public nonisolated func audioPlayerDidFinishPlaying(_: AVAudioPlayer, successfully _: Bool) {
            Task { @MainActor in
                stopPlayback()
            }
        }

        public nonisolated func audioPlayerDecodeErrorDidOccur(_: AVAudioPlayer, error _: Error?) {
            Task { @MainActor in
                stopPlayback()
            }
        }
    }
#endif // os(iOS)
