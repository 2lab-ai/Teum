//
//  AppNotificationDelegate.swift
//  App
//
//  Receives taps on Talk Alarm notifications.
//

import Foundation
import SwiftUI
import TeumApple
import UserNotifications

/// The app's notification delegate. A tap on a Talk Alarm notification becomes `tap`, which
/// `ContentView` turns into the mini-game (if any) and then a voice recording (`.prd/01-spec.md` D4).
@MainActor
public final class AppNotificationDelegate: NSObject, ObservableObject {
    public static let shared = AppNotificationDelegate()

    /// The last tapped Talk Alarm; `ContentView` clears it once it has started the flow.
    @Published public var tap: TalkAlarmStore.Tap?

    override private init() {
        super.init()
    }
}

extension AppNotificationDelegate: UNUserNotificationCenterDelegate {
    /// A Talk Alarm that fires while the app is open still shows its banner.
    public nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    public nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let tap = TalkAlarmStore.tap(userInfo: response.notification.request.content.userInfo)
        {
            Task { @MainActor in self.tap = tap }
        }
        completionHandler()
    }
}
