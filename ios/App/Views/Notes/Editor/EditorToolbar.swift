import TeumCore
import TeumApple
import PhotosUI
import SwiftUI
#if !EXTENSION
#endif

/// Toolbar component for the DayNoteEditorView
struct EditorToolbar: View {
    let hasChanges: Bool
    let onAudioRecorded: (URL, TimeInterval) async -> Bool
    let onAudioImported: (ImportedAudio) -> Void
    @Binding var selectedPhotos: [PhotosPickerItem]
    let onImages: ([NSItemProvider]) -> Void

    var body: some View {
        HStack(spacing: 14) {
            // Audio recording button
            AudioRecordingButton(onRecordingComplete: onAudioRecorded)

            // Import audio button
            VoiceMemosImportButton(onImport: onAudioImported)

            #if !EXTENSION
                // Media picker button
                PhotosPicker(
                    selection: $selectedPhotos,
                    maxSelectionCount: 10,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.primary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("note.addPhoto"))

                NoteImagePasteButton(receive: onImages)
            #endif

            Spacer()

            // Changes indicator
            if hasChanges {
                Image(systemName: "circle.fill")
                    .font(.system(size: 6))
                    .foregroundStyle(Color.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color("backgroundPrimary"))
    }
}
