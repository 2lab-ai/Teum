import TeumCore
import TeumApple
import SwiftUI

#if !EXTENSION
    /// Media thumbnail view component
    struct QuickNoteMediaThumbnail: View {
        let mediaAttachment: MediaAttachment
        let onRemove: () -> Void
        @State private var thumbnail: UIImage?
        private let mediaCacheService = MediaCacheService.shared

        var body: some View {
            ZStack(alignment: .topTrailing) {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .overlay(
                            Image(systemName: mediaAttachment.type == .video ? "video" : "photo")
                                .foregroundColor(.gray)
                        )
                }

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white)
                        .background(Circle().fill(Color.black.opacity(0.6)))
                        .font(.system(size: 16))
                }
                .accessibilityLabel(Text("note.removePhoto"))
                .offset(x: 4, y: -4)
            }
            .onAppear {
                loadThumbnail()
            }
        }

        private func loadThumbnail() {
            // Try to get from cache first
            mediaCacheService.getThumbnail(for: mediaAttachment.id.uuidString) { cachedImage in
                if let cachedImage {
                    thumbnail = cachedImage
                } else {
                    thumbnail = NoteImageSource.draftFile(mediaAttachment).flatMap { UIImage(contentsOfFile: $0.path) }
                }
            }
        }
    }

    /// Media thumbnail strip component
    struct QuickNoteMediaStrip: View {
        let mediaAttachments: [MediaAttachment]
        let onRemove: (MediaAttachment) -> Void

        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(mediaAttachments) { attachment in
                        QuickNoteMediaThumbnail(
                            mediaAttachment: attachment
                        ) { onRemove(attachment) }
                            .frame(width: 60, height: 60)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
#endif
