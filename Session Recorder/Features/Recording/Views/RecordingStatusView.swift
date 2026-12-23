import SwiftUI

/// `REC`/`PAUSED`, elapsed time, file size and remaining time while a recording exists (RF-4), or the seconds
/// left before it starts (recording-countdown RF-2).
struct RecordingStatusView: View {
    let state: RecordingState
    let liveInfo: RecordingLiveInfo

    var body: some View {
        if case .countdown(let secondsLeft) = state {
            countdown(secondsLeft: secondsLeft)
        } else {
            recordingInfo
        }
    }

    private func countdown(secondsLeft: Int) -> some View {
        VStack(spacing: 0) {
            Text("Recording starts in")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(verbatim: "\(secondsLeft)")
                .font(.system(size: 72, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RecordingLogic.formatCountdown(secondsLeft))
    }

    private var recordingInfo: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                stateBadge
                Text(RecordingLogic.formatElapsed(liveInfo.elapsedSeconds))
                    .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(isPaused ? .secondary : .primary)
            }

            HStack(spacing: 6) {
                Text(RecordingLogic.formatFileSize(liveInfo.fileSizeBytes))
                Text(verbatim: "·")
                Text(RecordingLogic.formatRemaining(liveInfo.remainingSeconds))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var isPaused: Bool {
        if case .paused = state { return true }
        return false
    }

    private var stateBadge: some View {
        (isPaused ? Text("PAUSED", comment: "Recording state badge") : Text(verbatim: "REC"))
            .font(.caption.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(isPaused ? Color.orange : Color.red, in: RoundedRectangle(cornerRadius: 4))
    }
}

#Preview("Countdown") {
    RecordingStatusView(state: .countdown(secondsLeft: 3), liveInfo: .zero)
        .padding()
}

#Preview("Recording") {
    RecordingStatusView(
        state: .recording,
        liveInfo: RecordingLiveInfo(elapsedSeconds: 3725, fileSizeBytes: 1_072_000_000, remainingSeconds: 5 * 3600)
    )
    .padding()
}

#Preview("Paused") {
    RecordingStatusView(
        state: .paused(.user),
        liveInfo: RecordingLiveInfo(elapsedSeconds: 125, fileSizeBytes: 36_000_000, remainingSeconds: 1500)
    )
    .padding()
}
