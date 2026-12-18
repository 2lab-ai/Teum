//
//  NoteDisplaySection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Note Display Settings Section

    struct NoteDisplaySection: View {
        @EnvironmentObject var languageManager: LanguageManager
        @Binding var compactGroupEnabled: Bool
        @Binding var compactGroupCharLimit: Int
        @Binding var compactGroupTimeGap: Int

        var onSave: () -> Void

        var body: some View {
            Section(NSLocalizedString("settings_section_note_display", comment: "")) {
                Toggle(NSLocalizedString("settings_compact_group", comment: ""), isOn: $compactGroupEnabled)
                    .onChange(of: compactGroupEnabled) {
                        onSave()
                    }

                if compactGroupEnabled {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(NSLocalizedString("settings_character_limit", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack {
                                Slider(value: Binding(
                                    get: { Double(compactGroupCharLimit) },
                                    set: { compactGroupCharLimit = Int($0) }
                                ), in: 100 ... 500, step: 20)
                                Text("\(compactGroupCharLimit)")
                                    .font(.system(.body, design: .monospaced))
                                    .frame(width: 45)
                            }
                        }
                        .onChange(of: compactGroupCharLimit) {
                            onSave()
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(NSLocalizedString("settings_time_gap_minutes", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                            HStack {
                                Slider(value: Binding(
                                    get: { Double(compactGroupTimeGap) },
                                    set: { compactGroupTimeGap = Int($0) }
                                ), in: 5 ... 120, step: 5)
                                Text("\(compactGroupTimeGap)")
                                    .font(.system(.body, design: .monospaced))
                                    .frame(width: 45)
                            }
                        }
                        .onChange(of: compactGroupTimeGap) {
                            onSave()
                        }

                        Text(String(
                            format: NSLocalizedString("settings_compact_group_desc", comment: ""),
                            compactGroupCharLimit,
                            compactGroupTimeGap
                        ))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

#endif
