import Foundation
import os
import TeumCore
import UserNotifications

/// The user's Talk Alarms and their local notifications (`.prd/01-spec.md` D4) — the one place
/// that stores alarms and the one place that registers their notifications.
///
/// Every change saves the list to the App Group and then makes the pending notifications equal to
/// it: all requests with `TalkAlarm.requestPrefix` are removed and one weekly repeating request
/// is added per weekday of every enabled alarm. The app also calls `reschedule()` at launch.
@MainActor
public final class TalkAlarmStore: ObservableObject {
    /// Keys of a Talk Alarm notification's `userInfo`; the app reads them when the user taps it.
    public enum UserInfoKey {
        public static let alarmID = "talkAlarmID"
        public static let gameKind = "talkAlarmGame"
        public static let gameDifficulty = "talkAlarmGameDifficulty"
    }

    @Published public private(set) var alarms: [TalkAlarm]
    /// The last scheduling failure, for the settings screen; nil when the notifications match.
    @Published public private(set) var schedulingError: String?

    private let defaults: UserDefaults
    private let center: UNUserNotificationCenter
    private let content: (TalkAlarm) -> UNMutableNotificationContent
    /// The reschedule in progress; the next one waits for it.
    private var scheduling: Task<Void, Never>?
    private static let log = Logger(subsystem: "study.labforadvanced.Mono", category: "TalkAlarm")

    /// - Parameter content: title, body and sound of an alarm's notification (localized by the app).
    public init(
        defaults: UserDefaults = .appGroup ?? .standard,
        center: UNUserNotificationCenter = .current(),
        content: @escaping (TalkAlarm) -> UNMutableNotificationContent
    ) {
        self.defaults = defaults
        self.center = center
        self.content = content
        alarms = Self.load(from: defaults)
    }

    /// Adds `alarm`, or replaces the alarm with the same id. Adding beyond `TalkAlarm.maxCount` is ignored.
    public func save(_ alarm: TalkAlarm) async {
        if let index = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[index] = alarm
        } else {
            guard alarms.count < TalkAlarm.maxCount else { return }
            alarms.append(alarm)
        }
        await commit()
    }

    public func delete(id: UUID) async {
        alarms.removeAll { $0.id == id }
        await commit()
    }

    public func setEnabled(_ isEnabled: Bool, id: UUID) async {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[index].isEnabled = isEnabled
        await commit()
    }

    /// Makes the pending notifications equal to the enabled alarms. Calls run one after another:
    /// a call that started with an older list cannot add its requests after a newer call.
    public func reschedule() async {
        let previous = scheduling
        let next = Task { @MainActor in
            await previous?.value
            await self.registerCurrentAlarms()
        }
        scheduling = next
        await next.value
    }

    private func registerCurrentAlarms() async {
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.hasPrefix(TalkAlarm.requestPrefix) })
        var failure: String?
        for alarm in alarms {
            let body = content(alarm)
            var info: [String: String] = [UserInfoKey.alarmID: alarm.id.uuidString]
            if let game = alarm.game {
                info[UserInfoKey.gameKind] = game.kind.rawValue
                info[UserInfoKey.gameDifficulty] = game.difficulty.rawValue
            }
            body.userInfo = info
            for trigger in alarm.triggers {
                var when = DateComponents()
                when.weekday = trigger.weekday
                when.hour = trigger.hour
                when.minute = trigger.minute
                let request = UNNotificationRequest(
                    identifier: alarm.requestIdentifier(for: trigger),
                    content: body,
                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
                )
                do {
                    try await center.add(request)
                } catch {
                    failure = error.localizedDescription
                    Self.log.error("Talk Alarm notification not scheduled: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        schedulingError = failure
    }

    /// A tapped Talk Alarm notification: which alarm, and the mini-game to play before recording.
    public struct Tap: Equatable, Sendable {
        public let alarmID: UUID
        public let game: MiniGame?
    }

    /// Reads a notification's `userInfo`; nil when it is not a Talk Alarm's.
    public nonisolated static func tap(userInfo: [AnyHashable: Any]) -> Tap? {
        guard let id = (userInfo[UserInfoKey.alarmID] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        let game = (userInfo[UserInfoKey.gameKind] as? String).flatMap(MiniGame.Kind.init(rawValue:)).map { kind in
            MiniGame(kind: kind, difficulty: (userInfo[UserInfoKey.gameDifficulty] as? String).flatMap(MiniGame.Difficulty.init(rawValue:)) ?? .medium)
        }
        return Tap(alarmID: id, game: game)
    }

    private func commit() async {
        if let data = try? JSONEncoder().encode(alarms) {
            defaults.set(data, forKey: SharedDataKey.talkAlarms)
        }
        await reschedule()
    }

    private static func load(from defaults: UserDefaults) -> [TalkAlarm] {
        guard let data = defaults.data(forKey: SharedDataKey.talkAlarms) else { return [] }
        do {
            return try JSONDecoder().decode([TalkAlarm].self, from: data)
        } catch {
            log.error("Stored Talk Alarms unreadable: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }
}
