import SwiftUI
import TeumApple
import UserNotifications
import WidgetKit

@main
struct TeumApp: App {
    @StateObject private var container = AppContainer()
    @StateObject private var notificationDelegate = AppNotificationDelegate.shared
    @AppStorage("hasCompletedTutorial") private var hasCompletedTutorial = false

    init() {
        // The delegate must be set before launch finishes, or a tap that launched the app is lost.
        UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            ThemedRootView(hasCompletedTutorial: hasCompletedTutorial, isSimulator: isRunningInSimulator)
                .inject(container)
                .onAppear {
                    // Widgets show what the app last stored; refresh them when the app opens.
                    WidgetCenter.shared.reloadAllTimelines()
                    container.dayNoteManager.cleanupOldDeletedNotes()
                    // Re-register Talk Alarm notifications in case the system dropped them.
                    // Permissions are asked when a feature is first used, not here.
                    Task { await container.talkAlarmStore.reschedule() }
                }
        }
    }

    private var isRunningInSimulator: Bool {
        #if targetEnvironment(simulator)
            true
        #else
            false
        #endif
    }
}
