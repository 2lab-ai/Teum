#if !EXTENSION
import Combine
import Foundation
import TeumCore
#if os(iOS)
import BackgroundTasks
import Network
import UIKit
#endif

/// Every trigger joins one writer. A manual request arriving during an idle
/// probe upgrades the next pass to a full, verified synchronization.
@MainActor
final class QueueBasedSyncScheduler {
    private let interval: TimeInterval = 10
    private let queue: SyncQueueManager
    private let run: @MainActor (Bool) async throws -> Void
    private var observers = Set<AnyCancellable>()
    private var timer: Timer?
    private var task: Task<Void, Error>?
    private var session = UUID()
    private var manualRequested = false
    private var editedWhileRunning = false
    private var runningManual = false
    private var completed = 0
    private var failures = 0
    private var retryAfter: Date?
    private var rateLimitedUntil: Date?
    private var lastProcessedDate: Date?
    private(set) var nextScheduledSync: Date?
    var isSchedulerActive: Bool { timer != nil }

    #if os(iOS)
    private static let identifier = "com.teum.github.sync"
    private static weak var active: QueueBasedSyncScheduler?
    private static var registered = false
    private var monitor: NWPathMonitor?
    private var wasOffline = false
    #endif

    init(queue: SyncQueueManager, run: @escaping @MainActor (Bool) async throws -> Void) {
        self.queue = queue
        self.run = run
        #if os(iOS)
        // Register during launch, even if the user's credentials are locked.
        if !Self.registered {
            Self.registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { work in
                Task { @MainActor in
                    guard let scheduler = Self.active else {
                        work.setTaskCompleted(success: false)
                        return
                    }
                    scheduler.scheduleBackground()
                    guard let sync = scheduler.trigger() else {
                        work.setTaskCompleted(success: false)
                        return
                    }
                    work.expirationHandler = { sync.cancel() }
                    do {
                        try await sync.value
                        work.setTaskCompleted(success: true)
                    } catch {
                        work.setTaskCompleted(success: false)
                    }
                }
            }
        }
        #endif
    }

    func start(runImmediately: Bool = true) {
        guard !isSchedulerActive else { return }
        let current = session
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.session == current else { return }
                #if os(iOS)
                guard UIApplication.shared.applicationState == .active else { return }
                #endif
                self.trigger()
            }
        }
        nextScheduledSync = timer?.fireDate
        queue.$queueCount.dropFirst().debounce(for: .milliseconds(1300), scheduler: DispatchQueue.main)
            .sink { [weak self] count in
                if count > 0, self?.session == current { self?.trigger(edited: true) }
            }.store(in: &observers)
        #if os(iOS)
        Self.active = self
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.scheduleBackground()
                if self?.queue.queueCount ?? 0 > 0 { self?.trigger(edited: true) }
            }.store(in: &observers)
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in
                guard let self, self.session == current else { return }
                if self.wasOffline, !offline, UIApplication.shared.applicationState == .active {
                    self.retryAfter = nil
                    self.trigger()
                }
                self.wasOffline = offline
            }
        }
        self.monitor = monitor
        monitor.start(queue: .main)
        #endif
        if runImmediately { trigger() }
    }

    func stop() {
        // An old request may ignore cancellation until its HTTP callback arrives.
        // Its completion must never clear a replacement task or its retry window.
        session = UUID()
        task?.cancel()
        task = nil
        timer?.invalidate()
        timer = nil
        observers.removeAll()
        manualRequested = false
        editedWhileRunning = false
        runningManual = false
        completed = 0
        failures = 0
        retryAfter = nil
        rateLimitedUntil = nil
        lastProcessedDate = nil
        nextScheduledSync = nil
        #if os(iOS)
        monitor?.cancel()
        monitor = nil
        wasOffline = false
        if Self.active === self {
            Self.active = nil
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        }
        #endif
    }

    @discardableResult
    func trigger(manual: Bool = false, edited: Bool = false) -> Task<Void, Error>? {
        guard isSchedulerActive else { return nil }
        if let task {
            if manual && !runningManual { manualRequested = true }
            if edited { editedWhileRunning = true }
            return task
        }
        let now = Date()
        guard rateLimitedUntil.map({ $0 <= now }) ?? true,
              manual || (retryAfter.map({ $0 <= now }) ?? true) else { return nil }
        let current = session
        manualRequested = manual
        task = Task { [weak self] in
            guard let self, self.session == current else { throw CancellationError() }
            defer {
                if self.session == current {
                    self.task = nil
                    self.runningManual = false
                    self.manualRequested = false
                    self.editedWhileRunning = false
                }
            }
            repeat {
                try Task.checkCancellation()
                self.runningManual = self.manualRequested
                self.manualRequested = false
                self.editedWhileRunning = false
                do {
                    try await self.run(!self.runningManual)
                    try Task.checkCancellation()
                    guard self.session == current else { throw CancellationError() }
                    self.completed += 1
                    self.lastProcessedDate = Date()
                    self.failures = 0
                    self.retryAfter = nil
                    self.rateLimitedUntil = nil
                    self.nextScheduledSync = self.timer?.fireDate
                } catch {
                    guard self.session == current, !Task.isCancelled else { throw CancellationError() }
                    self.deferRetry(after: error)
                    if !self.manualRequested || self.rateLimitedUntil != nil { throw error }
                }
            } while self.manualRequested || self.editedWhileRunning
        }
        return task
    }

    private func deferRetry(after error: Error) {
        failures = min(failures + 1, 6)
        var delay = min(120, 5 * pow(2.0, Double(failures - 1)))
        rateLimitedUntil = nil
        if let failure = error as? GitHubAPIError, case let .httpError(status) = failure,
           status == 429 || status == 403 {
            delay = max(60, delay)
            rateLimitedUntil = Date().addingTimeInterval(delay)
        }
        retryAfter = Date().addingTimeInterval(delay)
        nextScheduledSync = max(timer?.fireDate ?? Date(), retryAfter ?? Date())
    }

    #if os(iOS)
    private func scheduleBackground() {
        guard isSchedulerActive else { return }
        let request = BGProcessingTaskRequest(identifier: Self.identifier)
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = Date().addingTimeInterval(300)
        do { try BGTaskScheduler.shared.submit(request) } catch {
            MonoLogger.sync.warning("Background sync scheduling unavailable: \(error)")
        }
    }
    #endif

    func getStatistics() -> SchedulerStats {
        SchedulerStats(isActive: isSchedulerActive, lastProcessedDate: lastProcessedDate,
                       nextScheduledSync: nextScheduledSync, processedBatchCount: completed,
                       queueCount: queue.queueCount, isRateLimited: rateLimitedUntil.map { $0 > Date() } ?? false,
                       rateLimitResetDate: rateLimitedUntil)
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
