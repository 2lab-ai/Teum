import TeumCore
import TeumApple
import SwiftUI
#if !EXTENSION
#endif

struct CompactPostGroupComponent: View {
    let group: PostGroup
    let showDateHeader: Bool
    let onEdit: (DayNote) -> Void
    let onDelete: (DayNote) -> Void
    let onTimeClick: ((Date) -> Void)?

    @State private var hoveredNoteId: String?
    @State private var safariURL: IdentifiableURL?
    #if !EXTENSION
        @EnvironmentObject var themeManager: ThemeManager
        @EnvironmentObject var languageManager: LanguageManager
    #endif

    // Date information from the first post
    private var isFutureNote: Bool {
        group.posts.first?.date ?? Date() > Date()
    }

    private var isSunday: Bool {
        guard let firstDate = group.posts.first?.date else { return false }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: firstDate)
        return weekday == 1
    }

    private var weekday: String {
        guard let firstDate = group.posts.first?.date else { return "" }
        let dateFormatter = DateFormatter()
        #if !EXTENSION
            dateFormatter.locale = languageManager.appLocale
        #else
            dateFormatter.locale = Locale.current
        #endif
        dateFormatter.dateFormat = "E"
        return dateFormatter.string(from: firstDate)
    }

    private var dayNumber: String {
        guard let firstDate = group.posts.first?.date else { return "" }
        let dateFormatter = DateFormatter()
        #if !EXTENSION
            dateFormatter.locale = languageManager.appLocale
        #else
            dateFormatter.locale = Locale.current
        #endif
        dateFormatter.dateFormat = "d"
        return dateFormatter.string(from: firstDate)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            dateColumnView
            compactContentView
        }
        .padding(.horizontal)
        .sheet(item: $safariURL) { identifiableURL in
            SafariView(url: identifiableURL.url)
        }
        .contextMenu {
            Button(action: {
                // Copy all posts in the group
                let allText = group.posts.map(\.text).joined(separator: "\n\n")
                UIPasteboard.general.string = allText
            }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_copy_group", comment: ""), systemImage: "doc.on.doc.fill")
                #else
                    Label(NSLocalizedString("action_copy_group", comment: ""), systemImage: "doc.on.doc.fill")
                #endif
            })

            Menu(content: {
                ForEach(group.posts) { post in
                    Button(action: {
                        UIPasteboard.general.string = post.text
                    }, label: {
                        Text(String(post.text.prefix(30)) + (post.text.count > 30 ? "..." : ""))
                    })
                }
            }, label: {
                #if !EXTENSION
                    Label(NSLocalizedString("action_copy_individual", comment: ""), systemImage: "doc.on.doc")
                #else
                    Label(NSLocalizedString("action_copy_individual", comment: ""), systemImage: "doc.on.doc")
                #endif
            })
        }
    }

    @ViewBuilder
    private var dateColumnView: some View {
        if showDateHeader {
            VStack(spacing: 0) {
                Text(weekday)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.secondary)
                Text(dayNumber)
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundColor(isFutureNote ? .secondary : .primary)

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

    private var compactContentView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Reverse the posts order for compact view (oldest first)
            let reversedPosts = Array(group.posts.reversed())

            ForEach(Array(reversedPosts.enumerated()), id: \.element.id) { index, note in
                CompactNoteRowView(
                    note: note,
                    group: group,
                    isFirst: index == 0,
                    isLast: index == reversedPosts.count - 1,
                    isHovered: hoveredNoteId == note.id.uuidString,
                    onEdit: { onEdit(note) },
                    onDelete: { onDelete(note) },
                    onTimeClick: onTimeClick
                )
                .onHover { isHovered in
                    hoveredNoteId = isHovered ? note.id.uuidString : nil
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color("backgroundSecondary"))
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color("borderColor"), lineWidth: 0.5) }
        )
    }
}

/// Individual note row within a compact group
private struct CompactNoteRowView: View {
    let note: DayNote
    let group: PostGroup
    let isFirst: Bool
    let isLast: Bool
    let isHovered: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onTimeClick: ((Date) -> Void)?

    @State private var showingCalendar = false
    @StateObject private var viewModel = DiaryCardViewModel()
    @State private var showMenu = false
    @AppStorage("teum.allowLinkPreviews") private var allowLinkPreviews = false
    @EnvironmentObject var linkPreviewService: TeumApple.LinkPreviewService
    #if !EXTENSION
        @EnvironmentObject var languageManager: LanguageManager
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Show time range for the compact group
            if isFirst {
                HStack {
                    Button(action: {
                        // Click shows the newest post's time (first in original group)
                        onTimeClick?(group.posts.first?.date ?? note.date)
                    }, label: {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.caption)
                            // Show time range if multiple posts, otherwise single time
                            if group.posts.count > 1,
                               let oldestTime = group.posts.last?.date,
                               let newestTime = group.posts.first?.date
                            {
                                Text("\(timeString(from: oldestTime)) - \(timeString(from: newestTime))")
                                    .font(.footnote.weight(.medium))
                            } else {
                                Text(timeString(from: note.date))
                                    .font(.footnote.weight(.medium))
                            }
                        }
                        .foregroundColor(.secondary)
                        .contentShape([.interaction, .accessibility], Rectangle().inset(by: -13))
                    })
                    .buttonStyle(PlainButtonStyle())

                    Spacer()
                }
                .padding(.bottom, 8)
            }

            // Note content with inline menu
            HStack(alignment: .top, spacing: 8) {
                // Text content
                LinkDetectingText(
                    text: note.text,
                    font: .callout,
                    color: .primary
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                #if !EXTENSION
                    if note.hasText { NoteImageCopyButton(text: note.text) }
                #endif
                // Inline hamburger menu (show on hover or always on touch devices)
                Menu(content: {
                    Button(action: {
                        UIPasteboard.general.string = note.text
                    }, label: {
                        #if !EXTENSION
                            Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                        #else
                            Label(NSLocalizedString("action_copy", comment: ""), systemImage: "doc.on.doc")
                        #endif
                    })

                    #if !EXTENSION
                        AddToCalendarButton(presented: $showingCalendar)
                    #endif

                    Button(action: onEdit) {
                        #if !EXTENSION
                            Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                        #else
                            Label(NSLocalizedString("action_edit", comment: ""), systemImage: "square.and.pencil")
                        #endif
                    }

                    Button(role: .destructive, action: onDelete) {
                        #if !EXTENSION
                            Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                        #else
                            Label(NSLocalizedString("action_delete", comment: ""), systemImage: "trash")
                        #endif
                    }
                }, label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape([.interaction, .accessibility], Rectangle().inset(by: -10))
                })
                .opacity(isHovered || UIDevice.current.userInterfaceIdiom == .phone ? 1 : 0.3)
                .animation(.easeInOut(duration: 0.15), value: isHovered)
            }

            #if !EXTENSION
                .sheet(isPresented: $showingCalendar) {
                    NoteCalendarEditor(noteID: note.id, date: note.date)
                }
            #endif

            // Add line spacing between posts (not after the last one)
            if !isLast {
                Color.clear
                    .frame(height: 8)
            }

            // Show transcription status only for the last post
            if isLast {
                HStack {
                    if let status = note.transcriptionStatus {
                        TranscriptionStatusComponent(status: status)
                    }

                    Spacer()

                    Label(group.totalCharCount.formatted(), systemImage: "textformat")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 8)
            }

            // Link previews (if any)
            if !viewModel.linkPreviews.isEmpty || !viewModel.loadingURLs.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(viewModel.linkPreviews.keys), id: \.self) { url in
                        if let preview = viewModel.linkPreviews[url] {
                            LinkPreviewView(preview: preview) {
                                // Handle link tap
                            }
                            .transition(.opacity.combined(with: .scale))
                        }
                    }

                    ForEach(Array(viewModel.loadingURLs), id: \.self) { _ in
                        LinkPreviewLoadingView()
                            .transition(.opacity)
                    }
                }
                .padding(.top, 8)
                .animation(.easeInOut(duration: 0.3), value: viewModel.linkPreviews.count)
            }
        }
        .task(id: allowLinkPreviews) {
            if allowLinkPreviews {
                viewModel.loadPreviews(for: note.text, using: linkPreviewService)
            } else {
                viewModel.cancelAllTasks()
                viewModel.linkPreviews.removeAll()
            }
        }
        .onDisappear {
            viewModel.cancelAllTasks()
        }
    }

    private func timeString(from date: Date) -> String {
        let formatter = DateFormatter()
        #if !EXTENSION
            formatter.locale = languageManager.appLocale
        #else
            formatter.locale = Locale.current
        #endif
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
