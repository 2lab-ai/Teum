import TeumCore
import TeumApple
import SwiftUI
import UniformTypeIdentifiers
#if !EXTENSION
#endif

struct DiaryCardView: View {
    let note: DayNote
    let showDateHeader: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onTimeClick: ((Date) -> Void)?

    @State private var showingCalendar = false
    @StateObject private var viewModel = DiaryCardViewModel()
    @State private var showingMenu = false
    @State private var safariURL: IdentifiableURL?
    #if !EXTENSION
        @EnvironmentObject var themeManager: ThemeManager
        @EnvironmentObject var languageManager: LanguageManager
        @EnvironmentObject var mediaManager: MediaManager
    #endif
    @EnvironmentObject var linkPreviewService: TeumApple.LinkPreviewService

    // Optional audio recording provider - injected via init or environment
    var audioRecordingProvider: ((UUID) -> [AudioRecording])?

    #if !EXTENSION
        // HolidayService needs dependency injection
    #endif

    private var isFutureNote: Bool {
        note.date > Date()
    }

    private var isSunday: Bool {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: note.date)
        return weekday == 1
    }

    private var weekday: String {
        let dateFormatter = DateFormatter()
        #if !EXTENSION
            dateFormatter.locale = languageManager.appLocale
        #else
            dateFormatter.locale = Locale.current
        #endif
        dateFormatter.dateFormat = "E"
        return dateFormatter.string(from: note.date)
    }

    private var dayNumber: String {
        let dateFormatter = DateFormatter()
        #if !EXTENSION
            dateFormatter.locale = languageManager.appLocale
        #else
            dateFormatter.locale = Locale.current
        #endif
        dateFormatter.dateFormat = "d"
        return dateFormatter.string(from: note.date)
    }

    @ViewBuilder
    private var dateColumn: some View {
        if showDateHeader {
            VStack(spacing: 0) {
                Text(weekday)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isSunday ? .red : Color(hex: "#5C5C5C"))
                Text(dayNumber)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(isFutureNote ? .blue : .primary)

                // Holiday indicator
                #if !EXTENSION
                    // HolidayService requires proper dependency injection
                #endif
            }
            .frame(width: 56)
            .padding(.top, 16)
        } else {
            Color.clear
                .frame(width: 56)
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        HStack {
            Button(action: { onTimeClick?(note.date) }, label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 12))
                    Text(timeString(from: note.date))
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundColor(.secondary)
            })
            .buttonStyle(PlainButtonStyle())

            Spacer()

            #if !EXTENSION
                if note.hasText { NoteImageCopyButton(text: note.text) }
            #endif
            menuButton
        }
    }

    @ViewBuilder
    private var menuButton: some View {
        Menu {
            Button(action: { UIPasteboard.general.string = note.text }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                #else
                    Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                #endif
            })

            // Copy Audio button if audio recordings exist
            if let audioRecordings = audioRecordingProvider?(note.id), !audioRecordings.isEmpty {
                Button(action: { copyAudioToClipboard(audioRecordings.first!) }, label: {
                    Label("Copy Audio", systemImage: "waveform")
                })
            }

            // Copy Media button if media attachments exist
            if note.hasMediaAttachments, let mediaIds = note.mediaAttachmentIds, !mediaIds.isEmpty {
                Button(action: { copyMediaFromNote() }, label: {
                    Label("Copy Media", systemImage: "photo")
                })
            }

            #if !EXTENSION
                AddToCalendarButton(presented: $showingCalendar)
            #endif

            Button(action: { onEdit() }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                #else
                    Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                #endif
            })

            Button(role: .destructive, action: { onDelete() }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                #else
                    Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                #endif
            })
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16))
                .foregroundColor(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        HStack {
            if let status = note.transcriptionStatus {
                TranscriptionStatusComponent(status: status)
            }

            Spacer()

            Text("\(note.charCount) characters")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var audioRecordingsSection: some View {
        #if !EXTENSION
            if note.hasAudioRecording, let audioIds = note.audioRecordingIds {
                VStack(spacing: 8) {
                    if let provider = audioRecordingProvider {
                        let recordings = provider(note.id)
                        ForEach(Array(audioIds), id: \.self) { audioId in
                            if let recording = recordings.first(where: { $0.id == audioId }) {
                                AudioPlayerView(
                                    recording: recording,
                                    detectedLanguage: recording.transcriptionLanguage,
                                    isTranscribing: false,
                                    onLanguageChange: nil
                                )
                            }
                        }
                    } else {
                        // Fallback: Show audio indicator without player
                        HStack {
                            Image(systemName: "waveform")
                                .foregroundColor(.secondary)
                            Text("\(audioIds.count) audio recording\(audioIds.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(.top, 8)
            }
        #else
            // Widget: Show audio indicator if present
            if note.hasAudioRecording, let audioIds = note.audioRecordingIds {
                HStack {
                    Image(systemName: "waveform.circle.fill")
                        .foregroundColor(.secondary)
                    Text("\(audioIds.count) recording\(audioIds.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 4)
            }
        #endif
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // Date column
            dateColumn

            // Content
            VStack(alignment: .leading, spacing: 12) {
                // Header with time and menu
                headerSection

                // Note text with link detection
                LinkDetectingText(
                    text: note.text,
                    font: .system(size: 16),
                    color: .primary
                )

                // Character count and transcription status
                statusSection

                // Audio recordings
                audioRecordingsSection

                // Media attachments
                #if !EXTENSION
                    if note.hasMediaAttachments {
                        MediaAttachmentsScrollComponent(note: note)
                            .padding(.top, 8)
                    }
                #endif

                // Link previews
                if !viewModel.linkPreviews.isEmpty || !viewModel.loadingURLs.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(Array(viewModel.linkPreviews.keys), id: \.self) { url in
                            if let preview = viewModel.linkPreviews[url] {
                                LinkPreviewView(preview: preview) {
                                    safariURL = IdentifiableURL(url: url)
                                }
                                .transition(.opacity.combined(with: .scale))
                            }
                        }

                        ForEach(Array(viewModel.loadingURLs), id: \.self) { _ in
                            LinkPreviewLoadingView()
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.3), value: viewModel.linkPreviews.count)
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
        }
        .padding(.horizontal)
        .onAppear {
            viewModel.loadPreviews(for: note.text, using: linkPreviewService)
        }
        .onDisappear {
            viewModel.cancelAllTasks()
        }
        #if !EXTENSION
            .sheet(isPresented: $showingCalendar) {
                NoteCalendarEditor(noteID: note.id, date: note.date)
            }
        #endif
        .sheet(item: $safariURL) { identifiableURL in
            SafariView(url: identifiableURL.url)
        }
        .contextMenu {
            Button(action: { UIPasteboard.general.string = note.text }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                #else
                    Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                #endif
            })

            // Copy Audio button if audio recordings exist
            if let audioRecordings = audioRecordingProvider?(note.id), !audioRecordings.isEmpty {
                Button(action: { copyAudioToClipboard(audioRecordings.first!) }, label: {
                    Label("Copy Audio", systemImage: "waveform")
                })
            }

            // Copy Media button if media attachments exist
            if note.hasMediaAttachments, let mediaIds = note.mediaAttachmentIds, !mediaIds.isEmpty {
                Button(action: { copyMediaFromNote() }, label: {
                    Label("Copy Media", systemImage: "photo")
                })
            }

            #if !EXTENSION
                AddToCalendarButton(presented: $showingCalendar)
            #endif

            Button(action: { onEdit() }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                #else
                    Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                #endif
            })

            Button(role: .destructive, action: { onDelete() }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                #else
                    Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                #endif
            })
        }
    }

    private func timeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = languageManager.appLocale
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // MARK: - Copy Functions

    private func copyAudioToClipboard(_ recording: AudioRecording) {
        // Get the audio file URL
        let audioService = AudioRecordingService.shared
        let fileURL = audioService.recordingsDirectory.appendingPathComponent(recording.fileName)

        // Check if file exists
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            MonoLogger.app.warning("Audio file not found at: \(fileURL.path)")
            return
        }

        // Copy to pasteboard
        if let audioData = try? Data(contentsOf: fileURL) {
            let pasteboard = UIPasteboard.general

            // Set audio data with appropriate UTI
            pasteboard.setData(audioData, forPasteboardType: UTType.audio.identifier)

            // Also set the file URL for apps that prefer file URLs
            pasteboard.url = fileURL
        }
    }

    private func copyMediaFromNote() {
        #if !EXTENSION
            // Load media attachments for this note
            let attachments = mediaManager.getAttachments(for: note.id)
            if let firstAttachment = attachments.first {
                copyMediaToClipboard(firstAttachment)
            }
        #endif
    }

    private func copyMediaToClipboard(_ attachment: MediaAttachment) {
        Task {
            // Create media service instance
            guard let documentsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                return
            }

            let mediaService = MediaStorageService(documentsDirectory: documentsDir)

            // Extract file extension from original file name
            let fileExtension = (attachment.originalFileName as NSString).pathExtension.lowercased()
            let ext = fileExtension.isEmpty ? (attachment.type == .image ? "jpg" : "mp4") : fileExtension

            // Get the correct file name for each version
            let originalFileName = "\(attachment.id.uuidString)_original.\(ext)"
            let optimizedFileName = "\(attachment.id.uuidString)_optimized.\(ext)"

            // Try to load the media data
            var mediaData: Data?

            // First try to get the original
            if let url = mediaService.getMediaURL(fileName: originalFileName, version: .original) {
                mediaData = try? Data(contentsOf: url)
            }

            // Fallback to optimized version
            if mediaData == nil, let url = mediaService.getMediaURL(fileName: optimizedFileName, version: .optimized) {
                mediaData = try? Data(contentsOf: url)
            }

            // Copy to clipboard
            if let data = mediaData {
                await MainActor.run {
                    let pasteboard = UIPasteboard.general

                    if attachment.type == .image {
                        // For images, try to create UIImage and copy
                        if let image = UIImage(data: data) {
                            pasteboard.image = image

                            // Also set the raw data with proper UTI
                            if attachment.originalFileName.lowercased().hasSuffix(".png") {
                                pasteboard.setData(data, forPasteboardType: UTType.png.identifier)
                            } else {
                                pasteboard.setData(data, forPasteboardType: UTType.jpeg.identifier)
                            }
                        }
                    } else if attachment.type == .video {
                        // For videos, copy the data with video UTI
                        if attachment.originalFileName.lowercased().hasSuffix(".mov") {
                            pasteboard.setData(data, forPasteboardType: UTType.quickTimeMovie.identifier)
                        } else {
                            pasteboard.setData(data, forPasteboardType: UTType.mpeg4Movie.identifier)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Extracted Components

// TranscriptionStatusView moved to Components/TranscriptionStatusView.swift

// SimpleMediaAttachmentsView and SimpleThumbnailButton moved to Components/SimpleMediaAttachmentsView.swift

#if !EXTENSION

    // MediaAttachmentsScrollView moved to Components/MediaAttachmentsScrollView.swift

    // MediaImageView moved to Components/MediaImageView.swift

    // FullScreenImageView and ZoomableScrollView moved to Components/FullScreenImageView.swift and Components/ZoomableScrollView.swift
#endif

// MARK: - Preview

#if !EXTENSION
    #Preview {
        ScrollView {
            VStack(spacing: 16) {
                DiaryCardView(
                    note: DayNote(
                        id: UUID(),
                        date: Date(),
                        text: """
                        Check out this amazing article: \
                        https://www.apple.com/newsroom/2024/06/introducing-apple-intelligence-for-iphone-ipad-and-mac/

                        Also, here's a cool video: https://www.youtube.com/watch?v=dQw4w9WgXcQ
                        """,
                        audioRecordingIds: nil,
                        transcriptionStatus: .completed
                    ),
                    showDateHeader: true,
                    onEdit: {},
                    onDelete: {},
                    onTimeClick: { _ in }
                )

                DiaryCardView(
                    note: DayNote(
                        id: UUID(),
                        date: Date().addingTimeInterval(-86400),
                        text: """
                        Just a simple note without any links. \
                        This is a test note to see how it looks without previews.
                        """
                    ),
                    showDateHeader: true,
                    onEdit: {},
                    onDelete: {},
                    onTimeClick: { _ in }
                )
            }
            .padding(.vertical)
        }
        .environmentObject(ThemeManager())
        .environmentObject(TeumApple.LinkPreviewService())
    }
#endif

// CompactPostGroupView and CompactNoteRowView moved to Components/CompactPostGroupView.swift

#if !EXTENSION
/// One tap copies only the note's text as an image. No date, links to the note or account data.
struct NoteImageCopyButton: View {
    let text: String
    @State private var copiedPages = 0
    @State private var failed = false
    @State private var reset: Task<Void, Never>?

    var body: some View {
        Button {
            let images = NoteImagePages.render(text)
            guard !images.isEmpty else {
                failed = true
                return
            }
            PasteboardService().pasteImages(images)
            copiedPages = images.count
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIAccessibility.post(notification: .announcement, argument: confirmation)
            reset?.cancel()
            reset = Task {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copiedPages = 0 }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: copiedPages > 0 ? "checkmark.circle.fill" : "photo.on.rectangle")
                if copiedPages > 1 { Text(String(copiedPages)).font(.caption2) }
            }
            .foregroundStyle(copiedPages > 0 ? Color.green : Color.secondary)
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("note.copyImage")
        .accessibilityLabel(copiedPages > 0 ? confirmation : NSLocalizedString("note.copyImage", comment: ""))
        .alert(NSLocalizedString("note.imageTooLong", comment: ""), isPresented: $failed) {
            Button(NSLocalizedString("button_ok", comment: ""), role: .cancel) {}
        }
    }

    private var confirmation: String {
        String(format: NSLocalizedString("note.imageCopied", comment: ""), copiedPages)
    }
}

/// TextKit flows whole lines into consecutive pages, including composed Korean and emoji.
/// Limit memory for pasted books. Never copy a prefix and silently discard the rest.
enum NoteImagePages {
    static func render(_ text: String) -> [UIImage] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf16.count <= 32_000 else { return [] }
        let size = CGSize(width: 1080, height: 1350)
        let margin: CGFloat = 88
        let area = CGSize(width: size.width - 2 * margin, height: size.height - 2 * margin - 48)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 14
        let storage = NSTextStorage(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: text.count <= 80 ? 64 : text.count <= 240 ? 50 : 40, weight: .medium),
            .foregroundColor: UIColor(white: 0.09, alpha: 1),
            .paragraphStyle: style
        ])
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var pages: [(NSRange, CGFloat)] = []
        var end = 0
        while end < layout.numberOfGlyphs {
            guard pages.count < 12 else { return [] }
            let container = NSTextContainer(size: area)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            guard range.location == end, range.length > 0 else { return [] }
            pages.append((range, layout.usedRect(for: container).height))
            end = NSMaxRange(range)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return pages.enumerated().map { index, page in
            renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                let top = pages.count == 1 ? (size.height - page.1) / 2 : margin
                layout.drawGlyphs(forGlyphRange: page.0, at: CGPoint(x: margin, y: top))
                if pages.count > 1 {
                    let number = "\(index + 1) / \(pages.count)" as NSString
                    number.draw(at: CGPoint(x: margin, y: size.height - margin - 24),
                                withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .regular),
                                                 .foregroundColor: UIColor.darkGray])
                }
            }
        }
    }
}
#endif
