import Foundation
import Testing
@testable import Session_Recorder

/// Countdown without an audio source: nothing is captured, so these run on a Simulator without audio input.
@MainActor
struct RecordingCountdownTests {
    private let folder: TemporaryFolder
    private let viewModel: RecordingViewModel

    init() throws {
        folder = try TemporaryFolder()
        viewModel = RecordingViewModel(
            fileStore: SessionFileStore(sessionsDirectory: folder.folder("Sessions"), inProgressDirectory: folder.folder("InProgress"))
        )
    }

    private func waitUntilIdle() async throws {
        for _ in 0..<200 where viewModel.state != .idle {
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test func problemsAreReportedWithoutCountingDown() {
        viewModel.startRecording()
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice?.kind == .startFailed(.permissionRequired))
    }

    @Test func aCancelledCountdownLeavesNothing() async throws {
        // Long enough not to end by itself while the main thread is busy with other tests.
        viewModel.startCountdown(seconds: 30)
        #expect(viewModel.state == .countdown(secondsLeft: 30))
        #expect(viewModel.state.hasActiveRecording)
        // A double tap on Record does not cancel it.
        viewModel.cancelCountdown()
        #expect(viewModel.state == .countdown(secondsLeft: 30))

        try await Task.sleep(for: .milliseconds(600))
        viewModel.cancelCountdown()
        #expect(viewModel.state == .idle)
        // The cancelled countdown does not start a recording (or fail) later.
        try await Task.sleep(for: .seconds(2))
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice == nil)
        #expect(!fileExists(folder.folder("InProgress")))
    }

    @Test func theSourceIsCheckedAgainWhenTheCountdownEnds() async throws {
        viewModel.startCountdown(seconds: 1)
        try await waitUntilIdle()
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice?.kind == .startFailed(.permissionRequired))
        #expect(!fileExists(folder.folder("InProgress")))
    }

    @Test func missingAudioEndsALongCountdown() async throws {
        viewModel.startCountdown(seconds: 30)
        try await waitUntilIdle()
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice?.kind == .startFailed(.deviceUnavailable))
    }

    @Test func aDisconnectOrCallCancelsTheCountdown() {
        viewModel.startCountdown(seconds: 3)
        viewModel.handleCaptureEvent(.interruptionBegan)
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice?.kind == .countdownInterrupted)

        viewModel.startCountdown(seconds: 3)
        viewModel.handleCaptureEvent(.deviceDisconnected)
        #expect(viewModel.state == .idle)
        #expect(viewModel.notice?.kind == .countdownDisconnected(deviceName: "The audio device"))
    }
}
