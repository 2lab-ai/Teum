import TeumApple
import SwiftUI

struct WhisperSettingsView: View {
    @StateObject private var whisperService = WhisperTranscriptionService.shared
    @State private var apiKey: String = ""
    @State private var showingAPIKey = false
    @State private var isValidatingKey = false
    @State private var validationResult: Bool?
    @State private var configuration = WhisperConfiguration.load()

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "brain.head.profile")
                            .font(.title2)
                            .foregroundColor(.blue)

                        VStack(alignment: .leading) {
                            Text("OpenAI Whisper")
                                .font(.headline)
                            Text("Enhanced transcription accuracy")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    if whisperService.hasAPIKey() {
                        HStack {
                            Label(NSLocalizedString("api_key_configured", comment: ""), systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(.green)

                            Spacer()

                            Button("Remove") {
                                whisperService.setAPIKey("")
                                apiKey = ""
                                validationResult = nil
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("API Configuration") {
                if !whisperService.hasAPIKey() {
                    HStack {
                        if showingAPIKey {
                            TextField("sk-...", text: $apiKey)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        } else {
                            SecureField("sk-...", text: $apiKey)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        }

                        Button(
                            action: { showingAPIKey.toggle() },
                            label: {
                                Image(systemName: showingAPIKey ? "eye.slash" : "eye")
                                    .foregroundColor(.secondary)
                            }
                        )
                    }

                    HStack {
                        Button("Save API Key") {
                            saveAPIKey()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(apiKey.isEmpty || isValidatingKey)

                        if isValidatingKey {
                            ProgressView()
                                .scaleEffect(0.8)
                        }

                        if let result = validationResult {
                            Image(systemName: result ? "checkmark.circle" : "xmark.circle")
                                .foregroundColor(result ? .green : .red)
                        }
                    }
                }

                Link("Get your API key from OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
                    .font(.caption)
            }

            Section("Transcription Settings") {
                Toggle("Use Whisper when available", isOn: $configuration.useWhisperWhenAvailable)
                    .onChange(of: configuration.useWhisperWhenAvailable) { _, _ in
                        configuration.save()
                    }

                Toggle("Auto-detect language", isOn: $configuration.autoDetectLanguage)
                    .onChange(of: configuration.autoDetectLanguage) { _, _ in
                        configuration.save()
                    }

                if !configuration.autoDetectLanguage {
                    Picker("Preferred Language", selection: Binding(
                        get: { configuration.preferredLanguage ?? "en" },
                        set: { configuration.preferredLanguage = $0; configuration.save() }
                    )) {
                        Text("English").tag("en")
                        Text("한국어").tag("ko")
                        Text("中文").tag("zh")
                        Text("日本語").tag("ja")
                        Text("Español").tag("es")
                        Text("Français").tag("fr")
                        Text("Deutsch").tag("de")
                    }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(NSLocalizedString("about_whisper", comment: ""), systemImage: "info.circle")
                        .font(.headline)

                    Text("Whisper provides more accurate transcription, especially for:")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 4) {
                        Label(NSLocalizedString("multiple_languages", comment: ""), systemImage: "globe")
                        Label(NSLocalizedString("technical_terminology", comment: ""), systemImage: "book")
                        Label(NSLocalizedString("accents_and_dialects", comment: ""), systemImage: "waveform")
                        Label("Background noise", systemImage: "speaker.wave.3")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.leading)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("settings_whisper_transcription")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveAPIKey() {
        guard !apiKey.isEmpty else { return }

        isValidatingKey = true
        validationResult = nil

        Task {
            whisperService.setAPIKey(apiKey)
            let isValid = await whisperService.validateAPIKey()

            await MainActor.run {
                isValidatingKey = false
                validationResult = isValid

                if !isValid {
                    // Remove invalid key
                    whisperService.setAPIKey("")
                } else {
                    // Clear the input field for security
                    apiKey = ""
                }
            }
        }
    }
}

// MARK: - Preview

struct WhisperSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            WhisperSettingsView()
        }
    }
}
