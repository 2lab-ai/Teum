#if !EXTENSION
import TeumApple
import TeumCore
import SwiftUI

struct DayNoteCalendarView: View {
    @State private var selectedDate = Date()
    @State private var selectedNote: DayNote?
    @State private var adding = false
    @EnvironmentObject private var dayNoteManager: DayNoteManager
    @Binding var deepLinkDate: Date?
    var onSheetPresentedChange: (Bool) -> Void = { _ in }

    private var notes: [DayNote] {
        let grid = TimeGrid.onThisDevice
        return dayNoteManager.notes.filter { $0.isVisible && grid.isSameDay($0.date, selectedDate) }
    }

    var body: some View {
        VStack(spacing: 12) {
            YearScrollView(selectedDate: $selectedDate)
            Divider()
            HStack {
                Text(selectedDate, format: .dateTime.month().day().weekday())
                    .font(.headline)
                Spacer()
                Button("calendar_today") { selectedDate = Date() }
                    .font(.subheadline.weight(.medium))
                Button { adding = true } label: {
                    Image(systemName: "plus").frame(width: 36, height: 36)
                }
                .accessibilityLabel(Text("note.new"))
            }
            .padding(.horizontal, 16)

            ScrollView {
                LazyVStack(spacing: 10) {
                    if notes.isEmpty {
                        Button { adding = true } label: {
                            Label("calendar_add_note_placeholder", systemImage: "plus")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .background(Color("backgroundSecondary"), in: RoundedRectangle(cornerRadius: 14))
                    }
                    ForEach(notes) { note in
                        Button { selectedNote = note } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(note.date, style: .time)
                                        .monospacedDigit()
                                    if note.hasAudioRecording { Image(systemName: "waveform") }
                                    if note.hasMediaAttachments { Image(systemName: "photo") }
                                    Spacer()
                                    Image(systemName: "chevron.forward")
                                }
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                if note.hasText {
                                    Text(note.text)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(4)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Color("backgroundSecondary"), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
        }
        .onChange(of: deepLinkDate, initial: true) { openPendingDate() }
        .onAppear { _ = dayNoteManager.loadNotes() }
        .onChange(of: adding || selectedNote != nil) { _, shown in onSheetPresentedChange(shown) }
        .sheet(isPresented: $adding, onDismiss: openPendingDate) {
            DayNoteEditorView(note: nil, date: selectedDate) { _ in }
        }
        .sheet(item: $selectedNote, onDismiss: openPendingDate) { note in
            DayNoteEditorView(note: note, date: note.date) { _ in }
        }
    }

    private func openPendingDate() {
        guard !adding, selectedNote == nil, let date = deepLinkDate else { return }
        selectedDate = date
        deepLinkDate = nil
    }
}
#endif
