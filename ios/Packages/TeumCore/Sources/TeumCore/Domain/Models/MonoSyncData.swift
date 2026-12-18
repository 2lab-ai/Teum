//
//  MonoSyncData.swift
//  Domain
//

import Foundation

/// Complete app data structure for GitHub sync
public struct MonoSyncData: Codable {
    public let version: String
    public let timestamp: Date
    public let deviceId: String
    public let checksum: String
    public let data: AppData

    public init(version: String = "1.0", timestamp: Date = Date(), deviceId: String, data: AppData) {
        self.version = version
        self.timestamp = timestamp
        self.deviceId = deviceId
        self.data = data
        checksum = data.calculateChecksum()
    }

    /// All app data to be synced
    public struct AppData: Codable {
        // Settings
        public let language: String
        public let theme: ThemeConfiguration
        public let sundayColor: String
        public let showTodayTriangle: Bool
        public let accentColorHex: String?

        // D-Days
        public let ddays: [DDay]

        // Notes
        public let notes: [DayNote]

        // Widget Settings
        public let widgetConfigurations: [WidgetConfig]

        // Preserve legacy backup metadata without using it to control access.
        public let features: [String]
        public let notificationSettings: NotificationSettings

        // GitHub IDs (if any)
        public let githubIDs: [GitHubID]

        public init(
            language: String,
            theme: ThemeConfiguration,
            sundayColor: String,
            showTodayTriangle: Bool,
            accentColorHex: String?,
            ddays: [DDay],
            notes: [DayNote],
            widgetConfigurations: [WidgetConfig],
            features: [String] = [],
            notificationSettings: NotificationSettings,
            githubIDs: [GitHubID]
        ) {
            self.language = language
            self.theme = theme
            self.sundayColor = sundayColor
            self.showTodayTriangle = showTodayTriangle
            self.accentColorHex = accentColorHex
            self.ddays = ddays
            self.notes = notes
            self.widgetConfigurations = widgetConfigurations
            self.features = features
            self.notificationSettings = notificationSettings
            self.githubIDs = githubIDs
        }

        /// Calculate checksum for data integrity
        func calculateChecksum() -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            encoder.dateEncodingStrategy = .iso8601

            guard let data = try? encoder.encode(self),
                  let jsonString = String(data: data, encoding: .utf8)
            else {
                return ""
            }

            // Simple checksum using hash
            return String(jsonString.hashValue)
        }
    }
}

/// Theme configuration data
public struct ThemeConfiguration: Codable {
    public let primaryColor: String
    public let secondaryColor: String
    public let backgroundColor: String

    public init(primaryColor: String, secondaryColor: String, backgroundColor: String) {
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.backgroundColor = backgroundColor
    }
}

/// Widget configuration data
public struct WidgetConfig: Codable {
    public let widgetType: String
    public let configuration: [String: String]

    public init(widgetType: String, configuration: [String: String]) {
        self.widgetType = widgetType
        self.configuration = configuration
    }
}

/// Notification settings
public struct NotificationSettings: Codable {
    public let enabled: Bool
    public let dailyReminder: Bool
    public let reminderTime: String?

    public init(enabled: Bool, dailyReminder: Bool, reminderTime: String?) {
        self.enabled = enabled
        self.dailyReminder = dailyReminder
        self.reminderTime = reminderTime
    }
}

// MARK: - Sync Metadata

/// Metadata for sync operations
public struct SyncMetadata: Codable {
    public let syncId: String
    public let syncType: SyncType
    public let startTime: Date
    public var endTime: Date?
    public var status: SyncStatus
    public var error: String?
    public let dataSize: Int

    public enum SyncType: String, Codable {
        case full
        case incremental
        case manual
        case auto
    }

    public enum SyncStatus: String, Codable {
        case pending
        case inProgress = "in_progress"
        case completed
        case failed
    }

    public init(syncType: SyncType, dataSize: Int) {
        syncId = UUID().uuidString
        self.syncType = syncType
        startTime = Date()
        status = .pending
        self.dataSize = dataSize
    }
}

// MARK: - Device Info

/// Device information for multi-device support
public struct DeviceInfo: Codable {
    public let deviceId: String
    public let deviceName: String
    public let deviceModel: String
    public let osVersion: String
    public let appVersion: String
    public let lastSyncDate: Date?

    public init(
        deviceId: String,
        deviceName: String,
        deviceModel: String,
        osVersion: String,
        appVersion: String,
        lastSyncDate: Date?
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceModel = deviceModel
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.lastSyncDate = lastSyncDate
    }
}
