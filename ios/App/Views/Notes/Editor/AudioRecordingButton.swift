#if !EXTENSION
    import AVFoundation
    import TeumApple
    import SwiftUI
    #if canImport(UIKit)
        import UIKit
    #endif
    #if canImport(AVFAudio)
        import AVFAudio
    #endif

    struct AudioRecordingButton: View {
        @StateObject private var audioService = AudioRecordingService.shared
        @State private var showingPermissionDenied = false
        @State private var isAnimating = false
        @State private var recordingStartTime: Date?
        @State private var showingRecordingError = false
        @State private var recordingErrorMessage = ""

        let onRecordingComplete: (URL, TimeInterval) async -> Bool

        var body: some View {
            Button(action: handleRecordingToggle) {
                ZStack {
                    Circle()
                        .fill(audioService.state == .recording ? Color.red : Color.accentColor)
                        .frame(width: 44, height: 44)

                    if audioService.state == .recording {
                        Circle()
                            .stroke(Color.red.opacity(0.3), lineWidth: 3)
                            .frame(width: 52, height: 52)
                            .scaleEffect(isAnimating ? 1.2 : 1.0)
                            .opacity(isAnimating ? 0 : 1)
                            .animation(
                                .easeOut(duration: 1.0)
                                    .repeatForever(autoreverses: false),
                                value: isAnimating
                            )
                    }

                    Image(systemName: audioService.state == .recording ? "stop.fill" : "mic.fill")
                        .foregroundColor(.white)
                        .font(.system(size: 20))
                }
            }
            .alert("Microphone Access Required", isPresented: $showingPermissionDenied) {
                Button("OK", role: .cancel) {}
                Button("Open Settings") {
                    openSettings()
                }
            } message: {
                Text(NSLocalizedString("permission_microphone_required", comment: ""))
            }
            .alert("Recording Error", isPresented: $showingRecordingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(recordingErrorMessage)
            }
            .onAppear {
                // Reads the permission; the first tap asks for it.
                audioService.checkPermission()
            }
            .onChange(of: audioService.state) { oldState, newState in
                handleStateChange(oldState: oldState, newState: newState)
            }
        }

        private func handleRecordingToggle() {
            Task {
                if audioService.isPermissionGranted {
                    if audioService.state == .recording || audioService.state == .paused {
                        await RecordingIsland.shared.stopCurrent()
                    } else {
                        do {
                            try await startRecording()
                        } catch {
                            recordingErrorMessage = error.localizedDescription
                            showingRecordingError = true
                            if (error as? AudioRecordingError) == .permissionDenied {
                                showingPermissionDenied = true
                            }
                        }
                    }
                } else {
                    // Check permission using modern API
                    #if !EXTENSION
                        let permission = AVAudioApplication.shared.recordPermission
                        switch permission {
                        case .denied:
                            showingPermissionDenied = true
                        case .undetermined, .granted:
                            // Asks the first time; picks up a permission granted in iOS Settings.
                            if await audioService.requestPermission() {
                                do {
                                    try await startRecording()
                                } catch {
                                    recordingErrorMessage = error.localizedDescription
                                    showingRecordingError = true
                                }
                            }
                        default:
                            break
                        }
                    #else
                        await audioService.requestPermission()
                    #endif
                }
            }
        }

        private func openSettings() {
            #if !EXTENSION
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            #endif
        }

        private func handleStateChange(oldState: AudioRecordingState, newState: AudioRecordingState) {
            // Update animation state
            if newState == .recording {
                isAnimating = true
                recordingStartTime = Date()
            } else {
                isAnimating = false
            }

        }

        private func startRecording() async throws {
            guard audioService.state == .idle else { return }
            try await RecordingIsland.shared.start()
            RecordingIsland.shared.begin {
                do {
                    try await audioService.stopRecording()
                    guard let metadata = audioService.currentRecording else {
                        throw AudioRecordingError.recordingFailed
                    }
                    let file = audioService.audioFileURL(for: metadata)
                    guard FileManager.default.fileExists(atPath: file.path) else {
                        throw AudioRecordingError.invalidURL
                    }
                    return await onRecordingComplete(file, metadata.duration) ? .saved : .failed
                } catch {
                    recordingErrorMessage = error.localizedDescription
                    showingRecordingError = true
                    return .failed
                }
            }
        }
    }
#else
    // Provide empty implementation for extensions
    import SwiftUI

    struct AudioRecordingButton: View {
        let onRecordingComplete: (URL, TimeInterval) async -> Bool

        var body: some View {
            EmptyView()
        }
    }
#endif
