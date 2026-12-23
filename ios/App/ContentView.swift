//
//  ContentView.swift
//  App
//
// App/ContentView.swift
import AppIntents
import TeumApple
import TeumCore
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var recordingRequest = ShortcutRecordingRequest.shared
    @State private var selectedTab: Int = 0
    // 딥링크로 열릴 DDay의 id
    @State private var deepLinkDDayID: UUID?
    // 딥링크로 열릴 DayNote의 날짜
    @State private var deepLinkDayNoteDate: Date?
    @State private var deepLinkNoteID: UUID?
    // Quick note trigger for immediate editor
    @State private var shouldOpenQuickNote: Bool = false
    @State private var quickNoteTemplate: String?
    @State private var shouldStartRecording: Bool = false
    @EnvironmentObject private var languageManager: LanguageManager
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var notifications = AppNotificationDelegate.shared
    @EnvironmentObject private var dayNoteManager: DayNoteManager
    @EnvironmentObject private var ddayManager: DDayManager
    /// The storage failure the user last dismissed (`storageFailures`); a later failure shows again.
    @State private var dismissedNoteFailure = 0
    @State private var dismissedDDayFailure = 0
    /// The mini-game of the tapped Talk Alarm, shown before recording.
    @State private var alarmGame: MiniGame?
    /// What became of the recordings that were running when the app was cut off.
    @State private var recovery = InterruptedRecordings.Result.nothing

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                HomeView(record: startRecording, write: { openQuickNote(nil) },
                         openDay: openDay, openDate: openDDay)
                    .tabItem {
                        Label {
                            Text(NSLocalizedString("tab_home", comment: ""))
                        } icon: {
                            Image(systemName: "house")
                        }
                    }
                    .tag(0)
                    .id("home_\(languageManager.currentLanguage)")

                // DDayListView에 'deepLinkDDayID' 전달
                DDayListView(deepLinkDDayID: $deepLinkDDayID)
                    .tabItem {
                        Label {
                            Text(NSLocalizedString("tab_dday", comment: ""))
                        } icon: {
                            Image(systemName: "calendar")
                        }
                    }
                    .tag(1)
                    .id("dday_\(languageManager.currentLanguage)")

                DayNoteMainView(
                    deepLinkDate: $deepLinkDayNoteDate,
                    deepLinkNoteID: $deepLinkNoteID,
                    shouldOpenQuickNote: $shouldOpenQuickNote,
                    quickNoteTemplate: $quickNoteTemplate,
                    shouldStartRecording: $shouldStartRecording
                )
                .tabItem {
                    Label {
                        Text(NSLocalizedString("tab_notes", comment: ""))
                    } icon: {
                        Image(systemName: "note.text")
                    }
                }
                .tag(2)
                .id("notes_\(languageManager.currentLanguage)")

                SettingsView()
                    .tabItem {
                        Label {
                            Text(NSLocalizedString("tab_settings", comment: ""))
                        } icon: {
                            Image(systemName: "gearshape")
                        }
                    }
                    .tag(3)
                    .id("settings_\(languageManager.currentLanguage)")
            }
        }
        .id(languageManager.currentLanguage) // Force entire TabView to refresh
        .environment(\.locale, languageManager.appLocale) // Apply app's locale
        .tint(themeManager.accentColor)
        .background(Color("backgroundPrimary"))
        // Stored notes or D-Days that cannot be read: say so instead of losing new changes silently.
        .alert(
            NSLocalizedString("notes.storage_error.title", comment: ""),
            isPresented: undismissed(dayNoteManager.storageError, failures: dayNoteManager.storageFailures, dismissed: $dismissedNoteFailure)
        ) {
            Button(NSLocalizedString("button_ok", comment: ""), role: .cancel) {}
        } message: {
            Text(String(format: NSLocalizedString("notes.storage_error.message", comment: ""), dayNoteManager.storageError ?? ""))
        }
        .alert(
            NSLocalizedString("dday.storage_error.title", comment: ""),
            isPresented: undismissed(ddayManager.storageError, failures: ddayManager.storageFailures, dismissed: $dismissedDDayFailure)
        ) {
            Button(NSLocalizedString("button_ok", comment: ""), role: .cancel) {}
            if ddayManager.storeIsUnreadable {
                Button(NSLocalizedString("dday.storage_error.discard", comment: ""), role: .destructive) {
                    ddayManager.discardUnreadableDDays()
                }
            }
        } message: {
            Text(String(format: NSLocalizedString("dday.storage_error.message", comment: ""), ddayManager.storageError ?? ""))
        }
        .task { recovery = await InterruptedRecordings.save(from: .shared, to: dayNoteManager) }
        .alert(
            NSLocalizedString(recovery == .failed ? "voice.recovery_failed.title" : "voice.recovered.title", comment: ""),
            isPresented: Binding(get: { recovery != .nothing }, set: { if !$0 { recovery = .nothing } })
        ) {
            Button(NSLocalizedString("button_ok", comment: ""), role: .cancel) {}
        } message: {
            Text(NSLocalizedString(recovery == .failed ? "voice.recovery_failed.message" : "voice.recovered.message", comment: ""))
        }
        .fullScreenCover(item: $alarmGame) { game in
            TalkAlarmChallengeView(game: game) {
                alarmGame = nil
                startRecording()
            }
        }
        #if TEUM_CAPTURE && targetEnvironment(simulator)
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--teum-voice-fixture") {
                try? await Task.sleep(for: .milliseconds(600))
                startRecording()
            } else if arguments.contains("--teum-setup-preview") {
                selectedTab = 3
                try? await Task.sleep(for: .milliseconds(700))
                NotificationCenter.default.post(name: CaptureDemo.showGitHub, object: nil)
            } else {
                await CaptureDemo.play(tab: $selectedTab, notes: dayNoteManager, dates: ddayManager)
            }
        }
        #endif
        .onAppear { RecordingIsland.shared.dismissOrphans() }
        .onChange(of: recordingRequest.pending, initial: true) { _, _ in consumeRecordingRequest() }
        .onChange(of: scenePhase) { _, _ in consumeRecordingRequest() }
        // 앱으로 전달된 URL 스킴을 감지
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            switch link {
            case let .dday(id):
                openDDay(id)
            case let .note(id):
                deepLinkDayNoteDate = nil
                selectedTab = 2
                deepLinkNoteID = id
            case let .day(day):
                openDay(TimeGrid.onThisDevice.date(of: day))
            case .week:
                openDay(Date())
            case let .quickNote(template):
                openQuickNote(template)
            case .voiceNote:
                startRecording()
            }
        }
        // A tapped Talk Alarm: its mini-game first, if it has one, then a voice note.
        .onReceive(notifications.$tap.compactMap { $0 }) { tap in
            notifications.tap = nil
            if let game = tap.game {
                alarmGame = game
            } else {
                startRecording()
            }
        }
    }

    /// Opens the notes tab and starts a voice note in the quick-note input. Does not set
    /// `shouldOpenQuickNote`: that flag focuses the text field, and the notes tab only clears it
    /// when it appears.
    private func consumeRecordingRequest() {
        guard scenePhase == .active, recordingRequest.pending else { return }
        recordingRequest.pending = false
        startRecording()
    }

    private func openDay(_ day: Date) {
        deepLinkNoteID = nil
        deepLinkDayNoteDate = day
        selectedTab = 2
    }

    private func openDDay(_ id: UUID) {
        deepLinkDDayID = id
        selectedTab = 1
    }

    private func openQuickNote(_ template: String?) {
        quickNoteTemplate = template
        shouldOpenQuickNote = true
        selectedTab = 2
    }

    private func startRecording() {
        selectedTab = 2
        shouldStartRecording = true
    }

    /// Shows a storage error until the user dismisses it; the next refused edit shows it again.
    private func undismissed(_ error: String?, failures: Int, dismissed: Binding<Int>) -> Binding<Bool> {
        Binding(
            get: { error != nil && failures != dismissed.wrappedValue },
            set: { isPresented in if !isPresented { dismissed.wrappedValue = failures } }
        )
    }
}

#Preview {
    ContentView()
        .inject(AppContainer())
}

/// Retain one request across a cold launch until the app can present microphone permission.
/// The same quick-note path owns both an in-app recording and a shortcut recording.
@MainActor
private final class ShortcutRecordingRequest: ObservableObject {
    static let shared = ShortcutRecordingRequest()
    @Published var pending = false
}

struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start voice recording"
    static var description = IntentDescription("Start recording a voice note. Stop in Teum or from the Live Activity.")
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRecordingRequest.shared.pending = true
        return .result()
    }
}

struct TeumShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartRecordingIntent(), phrases: [
            "Start recording in \(.applicationName)",
            "Record a voice note in \(.applicationName)",
        ], shortTitle: "Record voice note", systemImageName: "waveform")
    }
}
