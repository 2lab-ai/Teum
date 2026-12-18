#if os(iOS) && !EXTENSION
    import EventKit
    import EventKitUI
    import SwiftUI
    import TeumCore

    /// Only the note's reference and suggested time leave Teum. The system editor
    /// lets the user choose a calendar and confirm or cancel without granting read access.
    struct NoteCalendarEditor: UIViewControllerRepresentable {
        let noteID: UUID
        let date: Date
        @Environment(\.dismiss) private var dismiss

        func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

        func makeUIViewController(context: Context) -> EKEventEditViewController {
            let store = context.coordinator.store
            let event = EKEvent(eventStore: store)
            let now = Date()
            event.startDate = date > now ? date : now.addingTimeInterval(30 * 60)
            event.endDate = event.startDate.addingTimeInterval(30 * 60)
            event.title = NSLocalizedString("note.calendar.title", comment: "")
            event.url = DeepLink.note(noteID).url
            let editor = EKEventEditViewController()
            editor.eventStore = store
            editor.event = event
            editor.editViewDelegate = context.coordinator
            return editor
        }

        func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

        @MainActor
        final class Coordinator: NSObject, EKEventEditViewDelegate {
            let store = EKEventStore()
            private let dismiss: DismissAction

            init(dismiss: DismissAction) {
                self.dismiss = dismiss
            }

            nonisolated func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
                Task { @MainActor in self.dismiss() }
            }
        }
    }

    struct AddToCalendarButton: View {
        @Binding var presented: Bool

        var body: some View {
            Button { presented = true } label: {
                Label(NSLocalizedString("note.calendar.add", comment: ""), systemImage: "calendar.badge.plus")
            }
        }
    }
#endif
