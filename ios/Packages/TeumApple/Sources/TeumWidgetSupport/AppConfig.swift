import Foundation

public enum AppConfig {
    public static let appGroupSuite = "group.study.labforadvanced.Mono"
}

public extension UserDefaults {
    static var appGroup: UserDefaults? { UserDefaults(suiteName: AppConfig.appGroupSuite) }
}

/// The one place that decides where files live.
///
/// Set the environment variable `TEUM_STORAGE_ROOT` to a folder and every file the app and
/// its packages write goes under it (`<root>/shared`, `<root>/documents`) instead of the real
/// App Group container and Documents. `make test` sets it to a temporary folder so package
/// tests never touch a real store.
public enum StorageLocation {
    public static let overrideEnvironmentKey = "TEUM_STORAGE_ROOT"

    /// Folder shared with the widget: the App Group container, or Documents when the group is unavailable.
    public static func sharedContainer(using fileManager: FileManager = .default) -> URL {
        if let root = overrideRoot { return root.appendingPathComponent("shared", isDirectory: true) }
        return fileManager.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupSuite)
            ?? documents(using: fileManager)
    }

    /// The voice recordings: `AudioRecordings` in the shared container. Recording, playback,
    /// Voice Memos import, export, import and sync all read and write this one folder.
    public static func recordings(using fileManager: FileManager = .default) -> URL {
        sharedContainer(using: fileManager).appendingPathComponent("AudioRecordings", isDirectory: true)
    }

    /// The app's own Documents folder.
    public static func documents(using fileManager: FileManager = .default) -> URL {
        if let root = overrideRoot { return root.appendingPathComponent("documents", isDirectory: true) }
        return fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static var overrideRoot: URL? {
        guard let path = ProcessInfo.processInfo.environment[overrideEnvironmentKey], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
