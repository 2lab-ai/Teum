#if !EXTENSION
import TeumApple
import SwiftUI

struct QuickNoteInputField: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let hasMediaSelected: Bool
    let recordingPhase: RecordingPhase
    let onMicTap: () -> Void
    let onSubmit: () -> Void
    let onImages: ([NSItemProvider]) -> Void

    private var canSubmit: Bool {
        hasMediaSelected || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 6) {
            NoteTextInput(text: $text, focused: $isFocused, multiline: false, onImages: onImages, submit: onSubmit)
                .focused($isFocused)
                .frame(height: 44)
            if recordingPhase == .preparingStart || recordingPhase == .finishingEnd {
                ProgressView().frame(width: 44, height: 44)
            } else {
                Button(action: canSubmit ? onSubmit : onMicTap) {
                    Image(systemName: canSubmit ? "arrow.up" : "mic.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color("backgroundPrimary"))
                        .frame(width: 36, height: 36)
                        .background(Color.primary, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(recordingPhase != .idle)
                .accessibilityLabel(canSubmit ? Text("note.send") : Text("note.record"))
                .accessibilityIdentifier(canSubmit ? "quickNote.submit" : "quickNote.record")
            }
        }
    }
}
#endif
