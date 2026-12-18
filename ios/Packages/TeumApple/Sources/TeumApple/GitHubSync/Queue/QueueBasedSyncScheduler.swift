#if os(iOS) && !EXTENSION
import BackgroundTasks
import Combine
import Foundation
import UIKit

/// Register once during launch, even when credentials are still locked. A local
/// queue event accelerates the next pass. An idle device still pulls remote edits.
@MainActor
final class QueueBasedSyncScheduler {
    private static let identifier = "com.teum.github.sync"
    private static weak var active: QueueBasedSyncScheduler?
    private static var registered = false
    private let interval: TimeInterval = 10
    private let queue: SyncQueueManager
    private let run: () async throws -> Void
    private var observers = Set<AnyCancellable>()
    private var timer: Timer?
    private var task: Task<Bool, Never>?
    private var lastProcessedDate: Date?
    private var retryAfter: Date?
    private(set) var nextScheduledSync: Date?
    var isSchedulerActive: Bool { timer != nil }

    init(queue: SyncQueueManager, run: @escaping () async throws -> Void) {
        self.queue = queue
        self.run = run
        if !Self.registered {
            Self.registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { work in
                Task { @MainActor in
                    guard let scheduler = Self.active else {
                        work.setTaskCompleted(success: false)
                        return
                    }
                    scheduler.scheduleBackground()
                    let sync = scheduler.trigger()
                    work.expirationHandler = { sync?.cancel() }
                    let success = await sync?.value ?? false
                    work.setTaskCompleted(success: success)
                }
            }
        }
    }

    func start() {
        guard !isSchedulerActive else { return }
        Self.active = self
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if UIApplication.shared.applicationState == .active { self?.trigger() }
            }
        }
        nextScheduledSync = Date().addingTimeInterval(interval)
        queue.$queueCount.dropFirst().debounce(for: .milliseconds(1300), scheduler: DispatchQueue.main)
            .sink { [weak self] count in
                if count > 0 { self?.trigger() }
            }.store(in: &observers)
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.scheduleBackground()
                if self?.queue.queueCount ?? 0 > 0 { self?.trigger() }
            }.store(in: &observers)
        trigger()
    }

    func stop() {
        task?.cancel()
        task = nil
        timer?.invalidate()
        timer = nil
        nextScheduledSync = nil
        observers.removeAll()
        if Self.active === self {
            Self.active = nil
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        }
    }

    @discardableResult
    func trigger() -> Task<Bool, Never>? {
        guard isSchedulerActive, retryAfter.map({ $0 <= Date() }) ?? true else { return nil }
        if let task { return task }
        task = Task { [weak self] in
            guard let self else { return false }
            defer { self.task = nil }
            do {
                try Task.checkCancellation()
                try await run()
                lastProcessedDate = Date()
                nextScheduledSync = timer?.fireDate
                retryAfter = nil
                return true
            } catch {
                if let failure = error as? GitHubAPIError, case let .httpError(status) = failure,
                   status == 429 || status == 403 {
                    retryAfter = Date().addingTimeInterval(3600)
                } else if !Task.isCancelled {
                    retryAfter = Date().addingTimeInterval(30)
                }
                return false
            }
        }
        return task
    }

    private func scheduleBackground() {
        guard isSchedulerActive else { return }
        let request = BGProcessingTaskRequest(identifier: Self.identifier)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = Date().addingTimeInterval(300)
        do { try BGTaskScheduler.shared.submit(request) } catch {
            MonoLogger.sync.warning("Background sync scheduling unavailable: \(error)")
        }
    }

    func getStatistics() -> SchedulerStats {
        SchedulerStats(isActive: isSchedulerActive, lastProcessedDate: lastProcessedDate,
                       nextScheduledSync: nextScheduledSync, processedBatchCount: lastProcessedDate == nil ? 0 : 1,
                       queueCount: queue.queueCount, isRateLimited: retryAfter.map { $0 > Date() } ?? false,
                       rateLimitResetDate: retryAfter)
    }
}

    // MARK: - Statistics Model

    public struct SchedulerStats {
        public let isActive: Bool
        public let lastProcessedDate: Date?
        public let nextScheduledSync: Date?
        public let processedBatchCount: Int
        public let queueCount: Int
        public let isRateLimited: Bool
        public let rateLimitResetDate: Date?

        public var timeUntilNextSync: TimeInterval? {
            guard let next = nextScheduledSync else { return nil }
            return next.timeIntervalSinceNow
        }

        public var formattedTimeUntilNextSync: String {
            guard let interval = timeUntilNextSync, interval > 0 else {
                return "Processing..."
            }

            let minutes = Int(interval / 60)
            let seconds = Int(interval.truncatingRemainder(dividingBy: 60))

            if minutes > 0 {
                return "\(minutes)m \(seconds)s"
            } else {
                return "\(seconds)s"
            }
        }
    }

#endif
