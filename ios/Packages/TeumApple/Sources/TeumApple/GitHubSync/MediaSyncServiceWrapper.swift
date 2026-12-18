#if os(iOS) && !EXTENSION
    import TeumCore
    import Foundation
    import SwiftUI

    // MARK: - Media Sync Service Wrapper

    /// Backward-compatible wrapper for MediaSyncService using the new unified GitHubFileSync
    @MainActor
    public final class MediaSyncService: ObservableObject, @preconcurrency MediaSyncServiceProtocol {
        @Published public private(set) var mediaSyncProgress: AudioSyncProgress?
        @Published public private(set) var isMediaSyncing = false

        private let fileSync: GitHubFileSync

        public init(seedWords: [String], mediaService: IMediaService) throws {
            fileSync = try GitHubFileSync(seedWords: seedWords, mediaService: mediaService)
        }

        public func syncMediaAttachments(for notes: [DayNote]) async throws {
            isMediaSyncing = true
            defer {
                isMediaSyncing = false
                mediaSyncProgress = nil
            }

            // Subscribe to progress
            mediaSyncProgress = fileSync.mediaSyncProgress

            try await fileSync.syncMedia(for: notes)
        }

        public func downloadMediaAttachments(for notes: [DayNote]) async throws {
            isMediaSyncing = true
            defer {
                isMediaSyncing = false
                mediaSyncProgress = nil
            }

            // Subscribe to progress
            mediaSyncProgress = fileSync.mediaSyncProgress

            try await fileSync.restoreContent(for: notes)
        }
    }

#endif
