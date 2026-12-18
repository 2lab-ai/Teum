import Combine
import Foundation

// MARK: - Transfer Task

/// Represents a single file transfer operation
public struct TransferTask: Identifiable, Equatable, Hashable {
    public let id = UUID()
    public let fileType: FileType
    public let localPath: URL?
    public let remotePath: String
    public let data: Data?
    public let size: Int64
    public let priority: Priority
    public let metadata: [String: Any]

    public enum FileType: String, CaseIterable {
        case backup
        case audio
        case media
        case thumbnail
        case export
        case manifest
    }

    public enum Priority: Int, Comparable {
        case low = 0
        case normal = 1
        case high = 2
        case critical = 3

        public static func < (lhs: Priority, rhs: Priority) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public init(
        fileType: FileType,
        localPath: URL? = nil,
        remotePath: String,
        data: Data? = nil,
        size: Int64,
        priority: Priority = .normal,
        metadata: [String: Any] = [:]
    ) {
        self.fileType = fileType
        self.localPath = localPath
        self.remotePath = remotePath
        self.data = data
        self.size = size
        self.priority = priority
        self.metadata = metadata
    }

    public static func == (lhs: TransferTask, rhs: TransferTask) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Transfer Policy

/// Defines the transfer behavior and constraints
public struct TransferPolicy {
    public let maxConcurrentTransfers: Int
    public let maxRetryAttempts: Int
    public let retryDelay: TimeInterval
    public let chunkSize: Int64
    public let conflictPolicy: ConflictPolicy
    public let backgroundSupport: Bool
    public let compressionEnabled: Bool

    public init(
        maxConcurrentTransfers: Int = 3,
        maxRetryAttempts: Int = 3,
        retryDelay: TimeInterval = 1.5,
        chunkSize: Int64 = 5 * 1024 * 1024, // 5MB
        conflictPolicy: ConflictPolicy = .overwrite,
        backgroundSupport: Bool = true,
        compressionEnabled: Bool = false
    ) {
        self.maxConcurrentTransfers = maxConcurrentTransfers
        self.maxRetryAttempts = maxRetryAttempts
        self.retryDelay = retryDelay
        self.chunkSize = chunkSize
        self.conflictPolicy = conflictPolicy
        self.backgroundSupport = backgroundSupport
        self.compressionEnabled = compressionEnabled
    }

    public static let `default` = TransferPolicy()

    public static let aggressive = TransferPolicy(
        maxConcurrentTransfers: 5,
        maxRetryAttempts: 5,
        retryDelay: 0.5,
        chunkSize: 10 * 1024 * 1024
    )

    public static let conservative = TransferPolicy(
        maxConcurrentTransfers: 1,
        maxRetryAttempts: 2,
        retryDelay: 3.0,
        chunkSize: 1024 * 1024
    )
}

// MARK: - Conflict Policy

public enum ConflictPolicy: String, CaseIterable {
    case overwrite // Replace remote with local
    case skip // Keep remote, skip upload
    case rename // Create new file with suffix
    case merge // Attempt to merge (JSON only)
    case newer // Keep the newer file
    case larger // Keep the larger file
}

// MARK: - Transfer Progress

/// Tracks the progress of a single transfer
public struct TransferProgress: Equatable {
    public let taskId: UUID
    public let bytesTransferred: Int64
    public let totalBytes: Int64
    public let state: TransferState
    public let startTime: Date
    public let estimatedTimeRemaining: TimeInterval?
    public let error: Error?

    public var percentComplete: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesTransferred) / Double(totalBytes)
    }

    public var isComplete: Bool {
        state == .completed || state == .failed
    }

    public init(
        taskId: UUID,
        bytesTransferred: Int64 = 0,
        totalBytes: Int64,
        state: TransferState = .pending,
        startTime: Date = Date(),
        estimatedTimeRemaining: TimeInterval? = nil,
        error: Error? = nil
    ) {
        self.taskId = taskId
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.state = state
        self.startTime = startTime
        self.estimatedTimeRemaining = estimatedTimeRemaining
        self.error = error
    }

    public static func == (lhs: TransferProgress, rhs: TransferProgress) -> Bool {
        lhs.taskId == rhs.taskId &&
            lhs.bytesTransferred == rhs.bytesTransferred &&
            lhs.totalBytes == rhs.totalBytes &&
            lhs.state == rhs.state &&
            lhs.startTime == rhs.startTime &&
            lhs.estimatedTimeRemaining == rhs.estimatedTimeRemaining
        // Note: We don't compare error as it's not Equatable
    }
}

// MARK: - Transfer State

public enum TransferState: String, CaseIterable {
    case pending
    case preparing
    case encrypting
    case uploading
    case downloading
    case decrypting
    case verifying
    case completed
    case failed
    case cancelled
    case paused
}

// MARK: - Aggregate Progress

/// Tracks progress across multiple transfers
public struct AggregateProgress: Equatable {
    public let totalTasks: Int
    public let completedTasks: Int
    public let failedTasks: Int
    public let totalBytes: Int64
    public let bytesTransferred: Int64
    public let activeTransfers: [TransferProgress]
    public let startTime: Date
    public let estimatedTimeRemaining: TimeInterval?

    public var percentComplete: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesTransferred) / Double(totalBytes)
    }

    public var tasksRemaining: Int {
        totalTasks - completedTasks - failedTasks
    }

    public var isComplete: Bool {
        tasksRemaining == 0 && activeTransfers.isEmpty
    }

    public var averageSpeed: Double {
        let elapsed = Date().timeIntervalSince(startTime)
        guard elapsed > 0 else { return 0 }
        return Double(bytesTransferred) / elapsed
    }

    public init(
        totalTasks: Int,
        completedTasks: Int = 0,
        failedTasks: Int = 0,
        totalBytes: Int64,
        bytesTransferred: Int64 = 0,
        activeTransfers: [TransferProgress] = [],
        startTime: Date = Date(),
        estimatedTimeRemaining: TimeInterval? = nil
    ) {
        self.totalTasks = totalTasks
        self.completedTasks = completedTasks
        self.failedTasks = failedTasks
        self.totalBytes = totalBytes
        self.bytesTransferred = bytesTransferred
        self.activeTransfers = activeTransfers
        self.startTime = startTime
        self.estimatedTimeRemaining = estimatedTimeRemaining
    }
}

// MARK: - Transfer Result

public enum TransferResult {
    case success(TransferTask)
    case failure(TransferTask, Error)
    case skipped(TransferTask, reason: String)
}

// MARK: - Transfer Error

public enum TransferError: LocalizedError {
    case fileTooLarge(size: Int64, maxSize: Int64)
    case encryptionFailed(Error)
    case uploadFailed(Error)
    case downloadFailed(Error)
    case decryptionFailed(Error)
    case networkUnavailable
    case quotaExceeded
    case invalidPath(String)
    case missingData
    case cancelled

    public var errorDescription: String? {
        switch self {
        case let .fileTooLarge(size, maxSize):
            "File too large: \(size / 1024 / 1024)MB exceeds limit of \(maxSize / 1024 / 1024)MB"
        case let .encryptionFailed(error):
            "Encryption failed: \(error.localizedDescription)"
        case let .uploadFailed(error):
            "Upload failed: \(error.localizedDescription)"
        case let .downloadFailed(error):
            "Download failed: \(error.localizedDescription)"
        case let .decryptionFailed(error):
            "Decryption failed: \(error.localizedDescription)"
        case .networkUnavailable:
            "Network connection unavailable"
        case .quotaExceeded:
            "Storage quota exceeded"
        case let .invalidPath(path):
            "Invalid path: \(path)"
        case .missingData:
            "Missing data for transfer"
        case .cancelled:
            "Transfer cancelled"
        }
    }
}
