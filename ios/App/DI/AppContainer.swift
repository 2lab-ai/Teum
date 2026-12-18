import Foundation
import SwiftUI
import TeumApple
import TeumCore
import UserNotifications
import WidgetKit

/// Builds the app's objects once, in dependency order, and hands them to the views
/// (`.prd/02-architecture.md` §3: the App target is screens and assembly). Every dependency is
/// passed in when an object is made; nothing is wired up later through a setter.
@MainActor
final class AppContainer: ObservableObject {
    // Environment objects (see `inject`)
    let dayNoteManager: DayNoteManager
    let ddayManager: DDayManager
    let streakManager: StreakManager
    let mediaManager: MediaManager
    let quickNoteManager: QuickNoteManager
    let gitHubSyncService: GitHubSyncService
    let gitHubSyncStateManager: GitHubSyncStateManager
    let themeManager: ThemeManager
    let languageManager: LanguageManager
    let linkPreviewService: LinkPreviewService
    let talkAlarmStore: TalkAlarmStore
    /// Made at launch so the year widget gets this year's holidays (without asking for calendar access).
    let holidayService: HolidayService

    // Read by individual screens through `@EnvironmentObject var container: AppContainer`
    let mediaApplicationService: MediaApplicationService
    let noteExporter: NoteExporter
    let noteImporter: NoteImporter

    private let transcriptionService: ITranscriptionService

    init() {
        let defaults = UserDefaults.appGroup ?? .standard
        let audioMetadata = AudioMetadataService(userDefaults: defaults)
        let mediaManager = MediaManager()
        let zipArchiver = ZipArchiver()

        // Notes, and the one sync queue every note change goes to
        let syncQueue = SyncQueueManager()
        let dayNoteManager = DayNoteManager(
            userDefaults: defaults,
            widgetReloader: WidgetCenter.shared,
            audioMetadataService: audioMetadata,
            syncScheduler: NoteSyncCoordinator(observer: SyncQueueObserver(queueManager: syncQueue))
        )

        // GitHub backup
        let keychain = KeychainService.shared
        let syncState = GitHubSyncStateManager(keychainService: keychain, subscriptionManager: SubscriptionManagerAdapter())
        gitHubSyncStateManager = syncState
        gitHubSyncService = GitHubSyncService(
            stateManager: syncState,
            keychainService: keychain,
            seedManager: SeedManager(keychain: keychain),
            repositoryManager: GitHubRepositoryManager(),
            dayNoteManager: dayNoteManager,
            syncQueueManager: syncQueue,
            mediaService: mediaManager,
            audioMetadata: audioMetadata
        )

        // Photos
        let eventPublisher = InMemoryEventPublisher()
        mediaApplicationService = MediaApplicationService(
            mediaUseCase: MediaNoteUseCase(
                noteRepository: NoteStore(defaults: defaults),
                mediaService: mediaManager,
                mediaDomainService: MediaDomainService(),
                eventPublisher: eventPublisher,
                logger: MonoLogger.general
            ),
            eventPublisher: eventPublisher
        )

        // Export and import
        noteExporter = NoteExporter(
            logger: ConsoleLogger(),
            zipArchiver: zipArchiver,
            audioMetadataService: audioMetadata,
            mediaManager: mediaManager
        )
        noteImporter = NoteImporter(zipArchiver: zipArchiver, mediaManager: mediaManager, audioMetadataService: audioMetadata)

        self.dayNoteManager = dayNoteManager
        self.mediaManager = mediaManager
        ddayManager = DDayManager(store: DDayStore(defaults: defaults))
        streakManager = StreakManager(noteProvider: InjectedNoteProvider(dayNoteManager: dayNoteManager))
        quickNoteManager = QuickNoteManager(dayNoteManager: dayNoteManager)
        themeManager = ThemeManager()
        languageManager = LanguageManager()
        linkPreviewService = LinkPreviewService(cache: nil, session: nil)
        talkAlarmStore = TalkAlarmStore(content: Self.talkAlarmNotification)
        holidayService = HolidayService(userDefaults: defaults)
        transcriptionService = OnDeviceTranscriptionService()
    }

    /// A transcription coordinator for one screen; each screen that transcribes makes its own.
    func makeTranscriptionCoordinator() -> TranscriptionCoordinator {
        DefaultTranscriptionCoordinator(transcriptionService: transcriptionService, configuration: .init(maxDuration: 0))
    }

    /// What a Talk Alarm notification says: the morning or evening question of `.prd/01-spec.md` §1.
    private static func talkAlarmNotification(for alarm: TalkAlarm) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("talk_alarm.notification_title", comment: "")
        content.body = switch alarm.question {
        case .morning: NSLocalizedString("talk_alarm.question.morning", comment: "")
        case .evening: NSLocalizedString("talk_alarm.question.evening", comment: "")
        }
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        return content
    }
}

extension View {
    /// Puts the container and the objects screens observe into the environment.
    func inject(_ container: AppContainer) -> some View {
        environmentObject(container)
            .environmentObject(container.themeManager)
            .environmentObject(container.languageManager)
            .environmentObject(container.dayNoteManager)
            .environmentObject(container.ddayManager)
            .environmentObject(container.streakManager)
            .environmentObject(container.linkPreviewService)
            .environmentObject(container.mediaManager)
            .environmentObject(container.gitHubSyncService)
            .environmentObject(container.gitHubSyncStateManager)
            .environmentObject(container.quickNoteManager)
            .environmentObject(container.talkAlarmStore)
            .environmentObject(container.holidayService)
    }
}
