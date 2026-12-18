import TeumApple
import SwiftUI

#if !EXTENSION
    /// Text input field component with action buttons
    struct QuickNoteInputField: View {
        @Binding var text: String
        @FocusState.Binding var isFocused: Bool
        let hasMediaSelected: Bool
        let recordingPhase: RecordingPhase
        let onMicTap: () -> Void
        let onSubmit: () -> Void

        var body: some View {
            HStack(spacing: 8) {
                TextField(NSLocalizedString("quick_note_placeholder", comment: ""), text: $text)
                    .focused($isFocused)
                    .accessibilityIdentifier("quickNote.input") // UITests: A4
                    .font(.system(size: 16))
                    .submitLabel(.done)

                actionButtons
            }
        }

        private var actionButtons: some View {
            HStack(spacing: 8) {

                // Submit button
                if !text.isEmpty || hasMediaSelected {
                    Button(action: onSubmit) {
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundColor(.blue)
                            .font(.system(size: 20))
                    }
                }
                else {
                    // Microphone button for voice recording with spinner during transitions
                    ZStack {
                        // Show spinner during state transitions
                        if recordingPhase == .preparingStart || recordingPhase == .finishingEnd {
                            ProgressView()
                                .scaleEffect(0.8)
                                .frame(width: 20, height: 20)
                        } else {
                            Button(action: onMicTap) {
                                Image(systemName: "mic.fill")
                                    .foregroundColor(recordingPhase == .recording ? .red : .blue)
                                    .font(.system(size: 20))
                            }
                            // Disable during all non-idle states to prevent multiple clicks
                            .disabled(recordingPhase != .idle)
                        }
                    }
                    .frame(width: 20, height: 20) // Fixed frame to prevent layout shift
                }
            }
        }
    }
#endif
