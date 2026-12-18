import TeumCore
import Foundation

// MARK: - Sync Operation Protocol

public protocol GitHubSyncOperationProtocol {
    func performSync() async throws
    func performInitialSync() async throws
    func triggerManualSync() async
}

// MARK: - Repository Management Protocol

public protocol GitHubRepositoryManagerProtocol {
    func createRepository(name: String, token: String) async throws
    func uploadToGitHub(_ data: Data, path: String, token: String, repoName: String, username: String) async throws
    func downloadFromGitHub(path: String, token: String, repoName: String, username: String) async throws -> Data
    func uploadFilesAsCommit(_ files: [(path: String, data: Data)], token: String, repoName: String, username: String, commitMessage: String, branch: String) async throws
    func deleteFromGitHub(path: String, token: String, repoName: String, username: String, message: String) async throws
}

// MARK: - Seed Management Protocol

public protocol SeedManagerProtocol {
    func generateNewSeed() -> String
    func validateSeed(_ seed: String) -> Bool
    func restoreFromSeed(_ seed: String, token: String) async throws -> SeedRestoreResult
    func storeSeed(_ seed: String) throws
    func retrieveStoredSeed() -> String?
    func deleteSeed()
    func hasSeed() -> Bool
}

// MARK: - Keychain Service Protocol

public protocol KeychainServiceProtocol {
    func save(_ value: String, forKey key: String)
    func load(forKey key: String) -> String?
    func delete(forKey key: String)
}

// MARK: - Encryption Protocol

public protocol EncryptionServiceProtocol {
    func encrypt(_ data: Data) -> Data?
    func decrypt(_ data: Data) -> Data
}

// MARK: - Audio Sync Protocol

public protocol AudioSyncServiceProtocol {
    func syncAudioRecordings(for notes: [DayNote]) async throws
    func restoreAudioRecordings(for notes: [DayNote]) async throws
    var audioSyncProgress: AudioSyncProgress? { get }
}

// MARK: - Media Sync Protocol

public protocol MediaSyncServiceProtocol {
    func syncMediaAttachments(for notes: [DayNote]) async throws
    func downloadMediaAttachments(for notes: [DayNote]) async throws
    var mediaSyncProgress: AudioSyncProgress? { get } // Reusing AudioSyncProgress for compatibility
}

// MARK: - State Manager Protocol

@MainActor
public protocol GitHubSyncStateManagerProtocol: AnyObject {
    // Auth State
    var githubToken: String? { get set }
    var githubUsername: String? { get set }

    // Seed State
    var encryptionSeed: String? { get set }
    var generatedSeed: String? { get set }

    // Sync State
    var isGitHubSyncEnabled: Bool { get set }
    var isSyncing: Bool { get set }
    var lastSyncDate: Date? { get set }
    var syncedNotesCount: Int { get set }
    var repoName: String? { get set }
    var pendingSyncCount: Int { get set }
    // Sync history (detailed)
    var syncHistory: [DetailedSyncHistoryEntry] { get set }

    // Transfer State
    var isTransferring: Bool { get set }

    // UI State
    var showingError: Bool { get set }
    var errorMessage: String { get set }
    var showingSuccessMessage: Bool { get set }
    var successMessage: String { get set }
}

// MARK: - Sync History Types

public struct DetailedSyncHistoryEntry {
    public let date: Date
    public let type: SyncType
    public let success: Bool
    public let itemsCount: Int
    public let dataSize: Int64

    public enum SyncType {
        case full
        case notes
    }

    public init(date: Date, type: SyncType, success: Bool, itemsCount: Int, dataSize: Int64) {
        self.date = date
        self.type = type
        self.success = success
        self.itemsCount = itemsCount
        self.dataSize = dataSize
    }

    public var formattedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    public var itemsCountText: String {
        "\(itemsCount) items"
    }

    public var dataSizeText: String {
        ByteCountFormatter.string(fromByteCount: dataSize, countStyle: .file)
    }
}

// MARK: - Result Types

public struct SeedRestoreResult {
    public let notes: [DayNote]
    public let repoName: String
    public let username: String
    public let hasAudioContent: Bool

    public init(notes: [DayNote], repoName: String, username: String, hasAudioContent: Bool) {
        self.notes = notes
        self.repoName = repoName
        self.username = username
        self.hasAudioContent = hasAudioContent
    }
}

// MARK: - Audio Sync Progress

public struct AudioSyncProgress {
    public let totalFiles: Int
    public let completedFiles: Int
    public let currentFileName: String?
    public let bytesTransferred: Int64
    public let totalBytes: Int64

    public var percentage: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesTransferred) / Double(totalBytes) * 100
    }

    public init(
        totalFiles: Int,
        completedFiles: Int,
        currentFileName: String?,
        bytesTransferred: Int64,
        totalBytes: Int64
    ) {
        self.totalFiles = totalFiles
        self.completedFiles = completedFiles
        self.currentFileName = currentFileName
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
    }
}
