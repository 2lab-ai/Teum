import ActivityKit
import AppIntents
import Combine
import Foundation
import TeumApple
import UIKit

/// One recording service, one owner. In-app and Live Activity
/// stops all route through the owner's existing completion path.
@MainActor
final class RecordingIsland {
    static let shared = RecordingIsland()

    private var sessionID: UUID?
    private var live: Activity<RecordingActivityAttributes>?
    private var observation: AnyCancellable?
    typealias Phase = RecordingActivityAttributes.Phase
    private var finish: (@MainActor () async -> Phase)?
    private var aborted: (@MainActor () -> Void)?
    private var isFinishing = false
    private var isStarting = false

    func start() async throws {
        let service = AudioRecordingService.shared
        guard !isStarting, sessionID == nil, service.state == .idle else {
            throw AudioRecordingError.recordingFailed
        }
        isStarting = true
        defer { isStarting = false }
        try await service.startRecording()
    }

    private init() {
        StopRecordingIntent.stop = { [weak self] id in await self?.stop(id: id) }
    }

    func dismissOrphans() {
        for old in Activity<RecordingActivityAttributes>.activities where old.attributes.id != sessionID {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func begin(aborted: @escaping @MainActor () -> Void = {}, finish: @escaping @MainActor () async -> Phase) {
        let service = AudioRecordingService.shared
        guard service.state == .recording, sessionID == nil else { return }
        let id = UUID()
        sessionID = id
        self.finish = finish
        self.aborted = aborted
        observation = service.$state.dropFirst().sink { [weak self] state in
            self?.transition(state, id: id)
        }
        // A denied request never interferes with audio capture or the stop button.
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        live = try? Activity.request(attributes: RecordingActivityAttributes(id: id),
                                     content: content(.recording), pushType: nil)
    }

    func stopCurrent() async {
        guard let sessionID else { return }
        await stop(id: sessionID)
    }

    private func stop(id: UUID) async {
        guard sessionID == id, let finish, !isFinishing else { return }
        isFinishing = true
        // Audio capture no longer keeps the process running after stop.
        // Finish the local write and dismissal if the screen is locked.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Save Teum recording")
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        let saving = content(.saving)
        let pending = live.map { activity in Task { await activity.update(saving) } }
        let result = await finish()
        await pending?.value
        if sessionID == id { await close(result) }
    }

    private func content(_ phase: Phase) -> ActivityContent<RecordingActivityAttributes.ContentState> {
        let service = AudioRecordingService.shared
        let now = Date()
        let elapsed = phase.canStop ? service.actualRecordingDuration : service.recordingTime
        let state = RecordingActivityAttributes.ContentState(now: now, elapsed: elapsed, phase: phase)
        return ActivityContent(state: state, staleDate: nil)
    }

    private func transition(_ state: AudioRecordingState, id: UUID) {
        // The service becomes idle before metadata is flushed. Wait for our
        // owner to report the actual write result when stopping intentionally.
        guard id == sessionID, !isFinishing else { return }
        switch state {
        case .paused, .recording:
            guard let live else { return }
            let update = content(state == .paused ? .paused : .recording)
            Task { await live.update(update) }
        case .idle, .playing:
            isFinishing = true
            aborted?()
            Task { await close(.failed) }
        }
    }

    private func close(_ phase: Phase) async {
        let ended = live
        let final = content(phase)
        observation = nil
        sessionID = nil
        finish = nil
        aborted = nil
        isFinishing = false
        live = nil
        guard let ended else { return }
        // Give the island a brief confirmation before dismissing. A newer take
        // has its own activity and is never ended by this task.
        await ended.update(final)
        try? await Task.sleep(for: .seconds(2))
        await ended.end(final, dismissalPolicy: .immediate)
    }
}
