import TeumApple
import TeumCore
import SwiftUI

#if !EXTENSION
    struct DDayDetailView: View {
        @State private var draftID = UUID()
        @State private var title: String
        @State private var date: Date

        // Color selection
        @State private var colorChoice: ColorChoice
        @State private var customColor: Color = .gray
        @State private var confirmDeletion = false
        @State private var failed = false

        let dday: DDay?
        let onSave: (DDay) -> Void
        let onDelete: (DDay) -> Void
        @Environment(\.dismiss) var dismiss
        @EnvironmentObject private var dates: DDayManager

        init(dday: DDay?,
             onSave: @escaping (DDay) -> Void,
             onDelete: @escaping (DDay) -> Void = { _ in })
        {
            self.dday = dday
            self.onSave = onSave
            self.onDelete = onDelete

            _title = State(initialValue: dday?.title ?? "")
            _date = State(initialValue: dday?.date ?? Date())

            let color = dday?.color
            let preset = ColorChoice.allCases.first { $0.ddayPreset != nil && $0.ddayPreset == color }
            _colorChoice = State(initialValue: color == nil ? .none : preset ?? .custom)
            if let color { _customColor = State(initialValue: Color(color)) }
        }

        private var draft: DDay {
            let color: HexColor? = switch colorChoice {
            case .none: nil
            case .gray, .paleRed: colorChoice.ddayPreset
            case .custom: HexColor(customColor)
            }
            return DDay(id: dday?.id ?? draftID, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        date: date, color: color)
        }

        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        Text(DDay.label(daysRemaining: draft.daysRemaining(from: Date(), grid: .onThisDevice)))
                            .font(.system(size: 48, weight: .bold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .listRowBackground(Color.clear)
                    }

                    Section {
                        TextField("label_title", text: $title)
                        DatePicker("label_date", selection: $date, displayedComponents: .date)
                    }

                    Section {
                        Picker("dday_color_option", selection: $colorChoice) {
                            ForEach(ColorChoice.allCases, id: \.self) { choice in
                                Text(choice.displayName()).tag(choice)
                            }
                        }
                        if colorChoice == .custom {
                            SwiftUI.ColorPicker("dday_custom_color", selection: $customColor, supportsOpacity: false)
                        }
                    }

                    if let dday {
                        Section {
                            Button(role: .destructive) { confirmDeletion = true } label: {
                                Label("label_delete", systemImage: "trash")
                            }
                            .confirmationDialog(Text(dday.title), isPresented: $confirmDeletion, titleVisibility: .visible) {
                                Button("label_delete", role: .destructive) { persist { onDelete(dday) } }
                                Button("button_cancel", role: .cancel) {}
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color("backgroundSecondary"))
                .navigationTitle(dday == nil ? Text("label_add_dday") : Text("label_edit_dday"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("button_cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("label_save") { persist { onSave(draft) } }
                            .disabled(draft.title.isEmpty)
                    }
                }
                .alert("dday.storage_error.title", isPresented: $failed) {
                    Button("button_ok", role: .cancel) {}
                } message: {
                    Text(dates.storageError ?? "")
                }
            }
        }

        private func persist(_ action: () -> Void) {
            let failures = dates.storageFailures
            action()
            if dates.storageFailures == failures {
                dismiss()
            } else {
                failed = true
            }
        }
    }

    private extension ColorChoice {
        /// The stored D-Day color of each preset; `.none` stores no color and `.custom` the picked one.
        var ddayPreset: HexColor? {
            switch self {
            case .gray: HexColor("#E5E5EA")
            case .paleRed: HexColor("#FFD6D6")
            case .none, .custom: nil
            }
        }
    }

    // 미리보기
    #Preview {
        DDayDetailView(dday: nil, onSave: { _ in }, onDelete: { _ in })
            .inject(AppContainer())
    }
#endif
