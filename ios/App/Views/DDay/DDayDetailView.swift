import TeumApple
import TeumCore
import SwiftUI
import WidgetKit

#if !EXTENSION
    struct DDayDetailView: View {
        @State private var title: String
        @State private var date: Date

        // Color selection
        @State private var colorChoice: ColorChoice
        @State private var customColor: Color = .red

        let dday: DDay?
        let onSave: (DDay) -> Void
        let onDelete: (DDay) -> Void
        @Environment(\.dismiss) var dismiss
        @EnvironmentObject var languageManager: LanguageManager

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

        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        TextField(NSLocalizedString("label_title", comment: ""), text: $title)
                        DatePicker(NSLocalizedString("label_date", comment: ""), selection: $date, displayedComponents: .date)
                    }

                    // ★ D-Day 색상 설정 섹션
                    Section {
                        Picker(NSLocalizedString("dday_color_option", comment: ""), selection: $colorChoice) {
                            ForEach(ColorChoice.allCases, id: \.self) { choice in
                                Text(choice.displayName()).tag(choice)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if colorChoice == .custom {
                        Section {
                            SwiftUI.ColorPicker(NSLocalizedString("dday_custom_color", comment: "Custom Color"), selection: $customColor, supportsOpacity: false)
                        }
                    }
                }
                .navigationTitle(dday == nil
                    ? Text(NSLocalizedString("label_add_dday", comment: ""))
                    : Text(NSLocalizedString("label_edit_dday", comment: ""))
                )
                .toolbar {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        // DELETE 버튼 (기존 DDay일 때만)
                        if let existingDDay = dday {
                            Button(role: .destructive) {
                                onDelete(existingDDay)
                                dismiss()
                            } label: {
                                Text(NSLocalizedString("label_delete", comment: ""))
                            }
                        }

                        // SAVE 버튼
                        Button(NSLocalizedString("label_save", comment: "")) {
                            let color: HexColor? = switch colorChoice {
                            case .none: nil
                            case .gray, .paleRed: colorChoice.ddayPreset
                            case .custom: HexColor(customColor)
                            }

                            // 기존 DDay 수정 or 새로 생성
                            let newDDay = DDay(
                                id: dday?.id ?? UUID(),
                                title: title,
                                date: date,
                                color: color
                            )

                            onSave(newDDay)
                            WidgetCenter.shared.reloadAllTimelines()
                            dismiss()
                        }
                    }
                }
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
    }
#endif
