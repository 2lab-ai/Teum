import Foundation

/// This random identifier lasts for one take. No filename, note, or transcript
/// crosses the lock-screen boundary.
public struct RecordingActivityAttributes: Codable, Sendable {
    public let id: UUID

    public init(id: UUID) { self.id = id }

    public enum Phase: String, Codable, Hashable, Sendable {
        case recording, paused, saving, saved, notSaved, failed

        public var canStop: Bool { self == .recording || self == .paused }
    }

    public struct ContentState: Codable, Hashable, Sendable {
        public let started: Date
        public let frozenAt: Date?
        public let phase: Phase

        /// Re-anchor the clock on resume, excluding time spent interrupted.
        public init(now: Date, elapsed: TimeInterval, phase: Phase) {
            started = now.addingTimeInterval(-max(0, elapsed))
            frozenAt = phase == .recording ? nil : now
            self.phase = phase
        }
    }
}

#if os(iOS)
    import ActivityKit
    import AppIntents

    @available(iOS 16.1, *)
    extension RecordingActivityAttributes: ActivityAttributes {}

    @available(iOS 17, *)
    public struct RecordingIntentsPackage: AppIntentsPackage {}

    /// The system executes a LiveActivityIntent in the host app. Only the app
    /// installs the handler, which checks the still-active recording identifier.
    @available(iOS 17, *)
    public struct StopRecordingIntent: LiveActivityIntent {
        public static var title: LocalizedStringResource = "Stop recording"
        public static var isDiscoverable: Bool { false }
        public static var openAppWhenRun: Bool { false }
        @Parameter(title: "Recording") public var recordingID: String
        @MainActor public static var stop: (@MainActor (UUID) async -> Void)?

        public init() {}
        public init(id: UUID) { recordingID = id.uuidString }

        @MainActor
        public func perform() async throws -> some IntentResult {
            if let id = UUID(uuidString: recordingID) { await Self.stop?(id) }
            return .result()
        }
    }
#endif
