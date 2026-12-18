import TeumApple
import SwiftUI

#if !EXTENSION
    /// Audio-related modifiers for QuickNoteInputView
    struct QuickNoteAudioModifier: ViewModifier {
        @ObservedObject var state: QuickNoteState
        let audioService: AudioRecordingService
        @Binding var shouldStartRecording: Bool
        let audioModule: QuickNoteAudioModule

        func body(content: Content) -> some View {
            content
                .alert("Microphone Access Required", isPresented: $state.showingPermissionDenied) {
                    Button("OK", role: .cancel) {}
                    Button("settings_open") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                } message: {
                    Text(NSLocalizedString("permission_microphone_required", comment: ""))
                }
                .alert("Recording Error", isPresented: $state.showingRecordingError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(AudioRecordingError.recordingFailed.localizedDescription)
                }
                .onAppear { audioService.checkPermission() }
                .onChange(of: shouldStartRecording, initial: true) { _, requested in
                    guard requested else { return }
                    shouldStartRecording = false
                    Task { await audioModule.startRecording() }
                }
        }
    }
#endif
