import TeumApple
import TeumCore
import SwiftUI
import WidgetKit

@MainActor
public class QuickNoteManager: ObservableObject {
    @Published var isQuickNoteMode: Bool = false
    @Published var quickNoteText: String = ""

    private let dayNoteManager: DayNoteManager
    private let appGroup = AppConfig.appGroupSuite

    public init(dayNoteManager: DayNoteManager) {
        self.dayNoteManager = dayNoteManager
        loadQuickNoteState()
    }

    // MARK: - Quick Note Templates

    func getQuickNoteTemplates() -> [QuickNoteTemplate] {
        [
            QuickNoteTemplate(
                id: "grateful",
                title: NSLocalizedString("quick_note_grateful", comment: ""),
                icon: "heart.fill",
                prompt: NSLocalizedString("quick_note_grateful_prompt", comment: "")
            ),
            QuickNoteTemplate(
                id: "accomplished",
                title: NSLocalizedString("quick_note_accomplished", comment: ""),
                icon: "checkmark.circle.fill",
                prompt: NSLocalizedString("quick_note_accomplished_prompt", comment: "")
            ),
            QuickNoteTemplate(
                id: "learned",
                title: NSLocalizedString("quick_note_learned", comment: ""),
                icon: "lightbulb.fill",
                prompt: NSLocalizedString("quick_note_learned_prompt", comment: "")
            ),
            QuickNoteTemplate(
                id: "feeling",
                title: NSLocalizedString("quick_note_feeling", comment: ""),
                icon: "face.smiling.fill",
                prompt: NSLocalizedString("quick_note_feeling_prompt", comment: "")
            ),
        ]
    }

    // MARK: - State Management

    func startQuickNote(template: QuickNoteTemplate? = nil) {
        isQuickNoteMode = true
        quickNoteText = template?.prompt ?? ""
    }

    func clearQuickNote() {
        isQuickNoteMode = false
        quickNoteText = ""
        saveQuickNoteState()
    }

    private func loadQuickNoteState() {
        guard let sharedDefaults = UserDefaults(suiteName: appGroup) else { return }
        quickNoteText = sharedDefaults.string(forKey: "pendingQuickNoteText") ?? ""
    }

    private func saveQuickNoteState() {
        guard let sharedDefaults = UserDefaults(suiteName: appGroup) else { return }

        if quickNoteText.isEmpty {
            sharedDefaults.removeObject(forKey: "pendingQuickNoteText")
        } else {
            sharedDefaults.set(quickNoteText, forKey: "pendingQuickNoteText")
        }
    }

    // MARK: - Widget Configuration

    func getQuickNoteWidgetConfiguration() -> QuickNoteConfig {
        guard let sharedDefaults = UserDefaults(suiteName: appGroup) else {
            return QuickNoteConfig()
        }

        return QuickNoteConfig(
            // The app has no settings for these: the widget's fixed defaults.
            showTemplates: false,
            defaultTemplate: nil,
            accentColor: "blue"
        )
    }

    func updateQuickNoteWidgetConfiguration(_ config: QuickNoteConfig) {
        guard let sharedDefaults = UserDefaults(suiteName: appGroup) else { return }

        sharedDefaults.set(config.showTemplates, forKey: "quickNoteShowTemplates")
        sharedDefaults.set(config.defaultTemplate, forKey: "quickNoteDefaultTemplate")
        sharedDefaults.set(config.accentColor, forKey: "quickNoteAccentColor")

        WidgetCenter.shared.reloadTimelines(ofKind: "QuickNoteWidget")
    }
}

// MARK: - Supporting Types

struct QuickNoteTemplate: Identifiable {
    let id: String
    let title: String
    let icon: String
    let prompt: String
}

struct QuickNoteConfig {
    var showTemplates: Bool = true
    var defaultTemplate: String?
    var accentColor: String = "blue"
}
