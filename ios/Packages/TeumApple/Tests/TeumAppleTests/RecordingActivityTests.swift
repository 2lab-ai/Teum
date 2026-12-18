import Foundation
import Testing
@testable import TeumApple

@Suite("Recording Live Activity")
struct RecordingActivityTests {
    typealias Attributes = RecordingActivityAttributes

    @Test("Only an active take can stop, and every other state freezes the elapsed time")
    func timerAndControls() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let phases: [Attributes.Phase] = [.recording, .paused, .saving, .saved, .notSaved, .failed]
        for phase in phases {
            for elapsed in [-0.5, 0, 0.1, 2.99, 3, 100, 300, 301.0, 3601, 86399, 95000] {
                let state = Attributes.ContentState(now: now, elapsed: elapsed, phase: phase)
                let data = try JSONEncoder().encode(state)
                let restored = try JSONDecoder().decode(Attributes.ContentState.self, from: data)
                let expected = max(0, elapsed)
                #expect(abs(now.timeIntervalSince(restored.started) - expected) < 0.001)
                #expect(restored.frozenAt == (phase == .recording ? nil : now))
                #expect(restored.phase == phase)
                #expect((restored.frozenAt == nil) == (phase == .recording))
                #expect(restored.phase.canStop == (phase == .recording || phase == .paused))
            }
        }
    }
}

@Suite("Audio session ownership")
struct AudioSessionLeaseTests {
    @Test("Playback cannot replace a recording, even during start or metadata writes")
    func recordingIsExclusive() {
        var lease = AudioSessionLease()
        #expect(lease.acquire(.recording) == true)
        #expect(lease.acquire(.playback) == false)
        #expect(lease.acquire(.recording) == false)
        #expect(lease.beginClose(.playback) == false)
        #expect(lease.beginClose(.recording) == true)
        #expect(lease.beginClose(.recording) == false)
        #expect(lease.acquire(.playback) == false)
        lease.release(.playback)
        #expect(lease.acquire(.recording) == false)
        lease.release(.recording)
        #expect(lease.acquire(.playback) == true)
    }

    @Test("Playback must release its session before the next capture activates audio")
    func playbackToRecording() {
        var lease = AudioSessionLease()
        #expect(lease.acquire(.playback) == true)
        lease.release(.playback)
        #expect(lease.acquire(.recording) == false)
        #expect(lease.beginClose(.playback) == true)
        #expect(lease.acquire(.recording) == false)
        lease.release(.playback)
        #expect(lease.acquire(.recording) == true)
        #expect(lease.beginClose(.playback) == false)
    }
}
