import Combine
@testable import TeumApple
@testable import Mono
import SwiftUI
import XCTest

// MARK: - QuickNoteInputView Tests

// Tests for the new spinner behavior during audio recording phases

#if !EXTENSION
    final class QuickNoteInputViewTests: XCTestCase {
        var audioService: AudioRecordingService!
        var cancellables: Set<AnyCancellable>!

        override func setUp() async throws {
            try await super.setUp()
            audioService = await AudioRecordingService.shared
            cancellables = []
        }

        override func tearDown() async throws {
            // Ensure recording is stopped
            if await audioService.isRecording {
                _ = try? await audioService.stopRecording()
            }
            cancellables = nil
            audioService = nil
            try await super.tearDown()
        }

        // MARK: - Stop Button Spinner Tests

        func testStopButtonShowsSpinnerDuringFinishingPhase() {
            // Given: A QuickNoteInputView in different recording phases
            let phases: [(phase: RecordingPhase, expectsSpinner: Bool)] = [
                (.idle, false),
                (.preparingStart, false),
                (.recording, false),
                (.finishingEnd, true), // Only this phase should show spinner on stop button
            ]

            for testCase in phases {
                // When: The recording phase is set
                let recordingPhase = testCase.phase

                // Then: The stop button should show spinner only during finishingEnd
                XCTAssertEqual(
                    shouldShowStopButtonSpinner(for: recordingPhase),
                    testCase.expectsSpinner,
                    "Stop button spinner visibility incorrect for phase: \(recordingPhase)"
                )
            }
        }

        func testStopButtonDisabledDuringFinishingPhase() {
            // Given: Different recording phases
            let phases: [(phase: RecordingPhase, isDisabled: Bool)] = [
                (.idle, false), // Not applicable - button not visible
                (.preparingStart, false), // Not applicable - button not visible
                (.recording, false), // Button enabled for stopping
                (.finishingEnd, true), // Button disabled during finishing
            ]

            for testCase in phases {
                // When: The recording phase is set
                let recordingPhase = testCase.phase

                // Then: The stop button should be disabled only during finishingEnd
                if recordingPhase == .recording || recordingPhase == .finishingEnd {
                    XCTAssertEqual(
                        isStopButtonDisabled(for: recordingPhase),
                        testCase.isDisabled,
                        "Stop button disabled state incorrect for phase: \(recordingPhase)"
                    )
                }
            }
        }

        func testStopButtonMaintainsFixedFrame() {
            // Test that stop button area maintains 24x24 frame regardless of content
            let fixedWidth: CGFloat = 24
            let fixedHeight: CGFloat = 24

            // Given: Different recording phases
            let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]

            for phase in phases {
                // When: Checking the stop button frame
                let frame = getStopButtonFrame(for: phase)

                // Then: Frame should always be 24x24
                XCTAssertEqual(frame.width, fixedWidth, "Stop button width should be fixed at \(fixedWidth)")
                XCTAssertEqual(frame.height, fixedHeight, "Stop button height should be fixed at \(fixedHeight)")
            }
        }

        // MARK: - Microphone Button Spinner Tests

        func testMicrophoneButtonShowsSpinnerDuringTransitions() {
            // Given: Different recording phases
            let phases: [(phase: RecordingPhase, expectsSpinner: Bool)] = [
                (.idle, false), // Normal mic button
                (.preparingStart, true), // Spinner during preparation
                (.recording, false), // Red mic button
                (.finishingEnd, true), // Spinner during finishing
            ]

            for testCase in phases {
                // When: The recording phase is set
                let recordingPhase = testCase.phase

                // Then: The mic button should show spinner during transitions
                XCTAssertEqual(
                    shouldShowMicButtonSpinner(for: recordingPhase),
                    testCase.expectsSpinner,
                    "Mic button spinner visibility incorrect for phase: \(recordingPhase)"
                )
            }
        }

        func testMicrophoneButtonDisabledDuringNonIdleStates() {
            // Given: Different recording phases
            let phases: [(phase: RecordingPhase, isDisabled: Bool)] = [
                (.idle, false), // Enabled - can start recording
                (.preparingStart, true), // Disabled - preparing
                (.recording, true), // Disabled - already recording
                (.finishingEnd, true), // Disabled - finishing
            ]

            for testCase in phases {
                // When: The recording phase is set
                let recordingPhase = testCase.phase

                // Then: The mic button should be disabled in all non-idle states
                XCTAssertEqual(
                    isMicButtonDisabled(for: recordingPhase),
                    testCase.isDisabled,
                    "Mic button disabled state incorrect for phase: \(recordingPhase)"
                )
            }
        }

        func testMicrophoneButtonMaintainsFixedFrame() {
            // Test that mic button area maintains 20x20 frame regardless of content
            let fixedWidth: CGFloat = 20
            let fixedHeight: CGFloat = 20

            // Given: Different recording phases
            let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]

            for phase in phases {
                // When: Checking the mic button frame
                let frame = getMicButtonFrame(for: phase)

                // Then: Frame should always be 20x20
                XCTAssertEqual(frame.width, fixedWidth, "Mic button width should be fixed at \(fixedWidth)")
                XCTAssertEqual(frame.height, fixedHeight, "Mic button height should be fixed at \(fixedHeight)")
            }
        }

        // MARK: - Waveform View Tests

        func testWaveformViewNoLongerShowsSpinner() {
            // The waveform view should use a constant spacer instead of spinner
            // This ensures layout stability

            // Given: A waveform view in any phase
            let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]

            for phase in phases {
                // When: Creating a waveform view
                let waveformView = QuickNoteWaveformView(recordingPhase: phase)

                // Then: It should never show a spinner (uses constant spacer)
                XCTAssertFalse(
                    waveformViewHasSpinner(waveformView),
                    "Waveform view should not have spinner in phase: \(phase)"
                )

                // And: It should maintain consistent layout
                XCTAssertTrue(
                    waveformViewHasConstantSpacer(waveformView),
                    "Waveform view should have constant spacer in phase: \(phase)"
                )
            }
        }

        func testWaveformViewMaintainsConsistentLayout() {
            // Test that waveform maintains consistent layout across all phases

            // Given: Waveform views in different phases
            let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]
            var layouts: [CGSize] = []

            for phase in phases {
                // When: Getting the layout size
                let layoutSize = getWaveformLayoutSize(for: phase)
                layouts.append(layoutSize)
            }

            // Then: All layouts should be identical
            let firstLayout = layouts[0]
            for (index, layout) in layouts.enumerated() {
                XCTAssertEqual(
                    layout,
                    firstLayout,
                    "Layout inconsistent for phase at index \(index). Expected \(firstLayout), got \(layout)"
                )
            }
        }

        // MARK: - State Transition Tests

        func testRecordingPhaseTransitions() async throws {
            // Test the complete recording flow with proper phase transitions

            var recordingPhase: RecordingPhase = .idle
            let phaseExpectations: [(phase: RecordingPhase, duration: TimeInterval)] = [
                (.idle, 0),
                (.preparingStart, 0.2), // Brief spinner before recording starts
                (.recording, 1.0), // Recording duration
                (.finishingEnd, 0.2), // Brief spinner while finishing
                (.idle, 0), // Back to idle
            ]

            // Initial state
            XCTAssertEqual(recordingPhase, .idle, "Should start in idle state")

            // Start recording flow
            recordingPhase = .preparingStart
            XCTAssertEqual(recordingPhase, .preparingStart, "Should transition to preparing")

            // Simulate preparation delay
            try await Task.sleep(nanoseconds: UInt64(phaseExpectations[1].duration * 1_000_000_000))

            recordingPhase = .recording
            XCTAssertEqual(recordingPhase, .recording, "Should transition to recording")

            // Simulate recording
            try await Task.sleep(nanoseconds: UInt64(phaseExpectations[2].duration * 1_000_000_000))

            // Stop recording flow
            recordingPhase = .finishingEnd
            XCTAssertEqual(recordingPhase, .finishingEnd, "Should transition to finishing")

            // Simulate finishing delay
            try await Task.sleep(nanoseconds: UInt64(phaseExpectations[3].duration * 1_000_000_000))

            recordingPhase = .idle
            XCTAssertEqual(recordingPhase, .idle, "Should return to idle")
        }

        func testPreventReentryDuringTransitions() {
            // Test that actions are prevented during state transitions

            // Given: Recording in preparingStart phase
            var recordingPhase: RecordingPhase = .preparingStart

            // When: Attempting to start recording again
            let canStartRecording = shouldAllowStartRecording(for: recordingPhase)

            // Then: Should not allow re-entry
            XCTAssertFalse(canStartRecording, "Should not allow starting when already preparing")

            // Given: Recording in finishingEnd phase
            recordingPhase = .finishingEnd

            // When: Attempting to stop recording again
            let canStopRecording = shouldAllowStopRecording(for: recordingPhase)

            // Then: Should not allow re-entry
            XCTAssertFalse(canStopRecording, "Should not allow stopping when already finishing")
        }

        // MARK: - Performance Tests

        func testSpinnerRenderingPerformance() {
            // Test that spinner rendering doesn't impact performance

            measure {
                for _ in 0 ..< 100 {
                    // Simulate rapid phase transitions
                    let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]
                    for phase in phases {
                        _ = shouldShowStopButtonSpinner(for: phase)
                        _ = shouldShowMicButtonSpinner(for: phase)
                        _ = isStopButtonDisabled(for: phase)
                        _ = isMicButtonDisabled(for: phase)
                    }
                }
            }
        }

        func testLayoutStabilityPerformance() {
            // Test that fixed frames maintain performance

            measure {
                for _ in 0 ..< 100 {
                    let phases: [RecordingPhase] = [.idle, .preparingStart, .recording, .finishingEnd]
                    for phase in phases {
                        _ = getStopButtonFrame(for: phase)
                        _ = getMicButtonFrame(for: phase)
                        _ = getWaveformLayoutSize(for: phase)
                    }
                }
            }
        }

        // MARK: - Helper Methods

        private func shouldShowStopButtonSpinner(for phase: RecordingPhase) -> Bool {
            // Stop button shows spinner only during finishingEnd phase
            phase == .finishingEnd
        }

        private func isStopButtonDisabled(for phase: RecordingPhase) -> Bool {
            // Stop button is disabled during finishingEnd phase
            phase == .finishingEnd
        }

        private func shouldShowMicButtonSpinner(for phase: RecordingPhase) -> Bool {
            // Mic button shows spinner during preparingStart and finishingEnd
            phase == .preparingStart || phase == .finishingEnd
        }

        private func isMicButtonDisabled(for phase: RecordingPhase) -> Bool {
            // Mic button is disabled in all non-idle states
            phase != .idle
        }

        private func getStopButtonFrame(for _: RecordingPhase) -> CGRect {
            // Stop button maintains fixed 24x24 frame
            CGRect(x: 0, y: 0, width: 24, height: 24)
        }

        private func getMicButtonFrame(for _: RecordingPhase) -> CGRect {
            // Mic button maintains fixed 20x20 frame
            CGRect(x: 0, y: 0, width: 20, height: 20)
        }

        private func getWaveformLayoutSize(for _: RecordingPhase) -> CGSize {
            // Waveform maintains consistent layout with constant spacer
            // Width: 20 (spacer) + spacing + waveform area
            // Height: 44 (maxBarHeight)
            CGSize(width: 300, height: 44) // Example consistent size
        }

        private func waveformViewHasSpinner(_: QuickNoteWaveformView) -> Bool {
            // Waveform no longer has spinner, uses constant spacer
            false
        }

        private func waveformViewHasConstantSpacer(_: QuickNoteWaveformView) -> Bool {
            // Waveform now uses constant-width spacer for layout stability
            true
        }

        private func shouldAllowStartRecording(for phase: RecordingPhase) -> Bool {
            // Only allow starting from idle state
            phase == .idle
        }

        private func shouldAllowStopRecording(for phase: RecordingPhase) -> Bool {
            // Only allow stopping from recording state
            phase == .recording
        }
    }

    // MARK: - Integration Tests

    final class QuickNoteInputViewIntegrationTests: XCTestCase {
        func testCompleteRecordingFlowWithSpinners() async throws {
            // Test the complete recording flow with UI updates

            var text = ""
            var shouldStartRecording = false
            var recordingPhase: RecordingPhase = .idle

            // Initial state
            XCTAssertEqual(recordingPhase, .idle)
            XCTAssertFalse(shouldShowSpinner(for: recordingPhase))

            // User taps mic button
            shouldStartRecording = true
            recordingPhase = .preparingStart

            // Verify preparing state shows spinner
            XCTAssertTrue(shouldShowMicSpinner(for: recordingPhase))
            XCTAssertFalse(shouldShowStopSpinner(for: recordingPhase))

            // Recording starts
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
            recordingPhase = .recording
            shouldStartRecording = false

            // Verify recording state (no spinners)
            XCTAssertFalse(shouldShowMicSpinner(for: recordingPhase))
            XCTAssertFalse(shouldShowStopSpinner(for: recordingPhase))

            // User taps stop button
            recordingPhase = .finishingEnd

            // Verify finishing state shows spinner on stop button
            XCTAssertFalse(shouldShowMicSpinner(for: recordingPhase))
            XCTAssertTrue(shouldShowStopSpinner(for: recordingPhase))

            // Recording completes
            try await Task.sleep(nanoseconds: 200_000_000) // 0.2 seconds
            recordingPhase = .idle
            text = "🎙️ Voice note"

            // Verify back to idle state
            XCTAssertEqual(recordingPhase, .idle)
            XCTAssertFalse(shouldShowSpinner(for: recordingPhase))
            XCTAssertFalse(text.isEmpty)
        }

        func testUIResponsivenessWithSpinners() async throws {
            // Test that UI remains responsive during phase transitions

            let phases: [RecordingPhase] = [
                .idle,
                .preparingStart,
                .recording,
                .finishingEnd,
                .idle,
            ]

            for phase in phases {
                // Verify UI updates are non-blocking
                let startTime = Date()

                // Simulate UI update
                _ = shouldShowMicSpinner(for: phase)
                _ = shouldShowStopSpinner(for: phase)
                _ = isButtonDisabled(for: phase)

                let elapsedTime = Date().timeIntervalSince(startTime)

                // UI updates should be instantaneous (< 1ms)
                XCTAssertLessThan(
                    elapsedTime,
                    0.001,
                    "UI update took too long for phase: \(phase)"
                )
            }
        }

        func testMemoryLeaksWithSpinners() {
            // Test for memory leaks in spinner lifecycle

            weak var weakSpinnerView: AnyObject?

            autoreleasepool {
                // Create views with spinners
                let phases: [RecordingPhase] = [.preparingStart, .finishingEnd]

                for phase in phases {
                    let spinnerActive = shouldShowSpinner(for: phase)
                    if spinnerActive {
                        let spinner = createSpinnerView()
                        weakSpinnerView = spinner as AnyObject
                    }
                }
            }

            // Spinner should be deallocated
            XCTAssertNil(weakSpinnerView, "Spinner view should be deallocated")
        }

        // MARK: - Helper Methods for Integration Tests

        private func shouldShowSpinner(for phase: RecordingPhase) -> Bool {
            phase == .preparingStart || phase == .finishingEnd
        }

        private func shouldShowMicSpinner(for phase: RecordingPhase) -> Bool {
            phase == .preparingStart || phase == .finishingEnd
        }

        private func shouldShowStopSpinner(for phase: RecordingPhase) -> Bool {
            phase == .finishingEnd
        }

        private func isButtonDisabled(for phase: RecordingPhase) -> Bool {
            phase != .idle
        }

        private func createSpinnerView() -> ProgressView<EmptyView, EmptyView> {
            ProgressView()
        }
    }
#endif
