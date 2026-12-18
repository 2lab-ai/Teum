import TeumApple
import TeumCore
import SwiftUI
#if !EXTENSION
#endif

/// Media attachments section for DayNoteEditor
struct EditorMediaSection: View {
    @Binding var mediaAttachments: [MediaAttachment]
    let onRemove: (MediaAttachment) -> Void

    var body: some View {
        #if !EXTENSION
            if !mediaAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mediaAttachments) { attachment in
                            EditableMediaThumbnailView(
                                attachment: attachment
                            ) {
                                onRemove(attachment)
                            }
                            .frame(width: 80, height: 80)
                        }
                    }
                    .padding(.horizontal)
                }
                .frame(height: 100)
                .background(Color(UIColor.secondarySystemBackground))
            }
        #endif
    }
}
