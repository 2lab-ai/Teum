//
//  VoiceRecordingSection.swift
//  App
//

import TeumApple
import SwiftUI

#if !EXTENSION

    // MARK: - Voice Recording Settings Section

    struct VoiceRecordingSection: View {
        @EnvironmentObject var languageManager: LanguageManager

        var body: some View {
            Section(NSLocalizedString("settings_section_voice_recording", comment: "")) {
                NavigationLink(destination: TalkAlarmSettingsView()) {
                    HStack {
                        Image(systemName: "alarm")
                        VStack(alignment: .leading) {
                            Text(NSLocalizedString("settings_talk_alarm", comment: ""))
                            Text(NSLocalizedString("settings_talk_alarm_desc", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Label("On-device transcription", systemImage: "waveform")
                    Text("Teum saves your audio first. Transcription requires on-device recognition for your language.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

#endif
