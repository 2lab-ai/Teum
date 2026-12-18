#if !EXTENSION
    import TeumApple
    import SwiftUI
    #if canImport(UIKit)
        import UIKit
    #endif

    struct AudioRecordingButton: View {
        @StateObject private var audioService = AudioRecordingService.shared
        @State private var showingPermissionDenied = false
        @State private var isAnimating = false
        @State private var isBusy = false
        @State private var showingRecordingError = false
        @State private var recordingErrorMessage = ""

        let onRecordingComplete: (URL, TimeInterval) async -> Bool

        var body: some View {
            Button(action: handleRecordingToggle) {
                ZStack {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 44, height: 44)

                    if audioService.state == .recording {
                        Circle()
                            .stroke(Color.primary.opacity(0.3), lineWidth: 3)
                            .frame(width: 52, height: 52)
                            .scaleEffect(isAnimating ? 1.2 : 1.0)
                            .opacity(isAnimating ? 0 : 1)
                            .animation(
                                .easeOut(duration: 1.0)
                                    .repeatForever(autoreverses: false),
                                value: isAnimating
                            )
                    }

                    Image(systemName: audioService.isRecording ? "stop.fill" : "mic.fill")
                        .foregroundColor(Color("backgroundPrimary"))
                        .font(.system(size: 20))
                }
            }
            .disabled(isBusy)
            .accessibilityLabel(audioService.isRecording ? Text("Stop recording") : Text("Start recording"))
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
            .onChange(of: audioService.state, initial: true) { _, newState in
                isAnimating = newState == .recording
            }
        }

        private func handleRecordingToggle() {
            guard !isBusy else { return }
            isBusy = true
            Task {
                defer { isBusy = false }
                if audioService.isRecording {
                    await RecordingIsland.shared.stopCurrent()
                    return
                }
                if !audioService.isPermissionGranted {
                    guard await audioService.requestPermission() else {
                        showingPermissionDenied = true
                        return
                    }
                }
                do {
                    try await startRecording()
                } catch AudioRecordingError.permissionDenied {
                    showingPermissionDenied = true
                } catch {
                    showError(error)
                }
            }
        }

        private func showError(_ error: Error) {
            recordingErrorMessage = error.localizedDescription
            showingRecordingError = true
        }

        private func openSettings() {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }

        private func startRecording() async throws {
            try await RecordingIsland.shared.start()
            RecordingIsland.shared.begin(aborted: { showError(AudioRecordingError.recordingFailed) }) {
                do {
                    try await audioService.stopRecording()
                    guard let metadata = audioService.currentRecording else {
                        throw AudioRecordingError.recordingFailed
                    }
                    let file = audioService.audioFileURL(for: metadata)
                    guard FileManager.default.fileExists(atPath: file.path) else {
                        throw AudioRecordingError.invalidURL
                    }
                    guard await onRecordingComplete(file, metadata.duration) else {
                        throw AudioRecordingError.recordingFailed
                    }
                    return .saved
                } catch {
                    showError(error)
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
