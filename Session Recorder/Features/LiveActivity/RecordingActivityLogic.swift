#if os(iOS)
import ActivityKit
import Foundation

/// Pure decisions of the recording Live Activity (live-activity spec).
enum RecordingActivityLogic {
    /// iOS ends a Live Activity after 8 hours.
    static let systemLifetimeSeconds: TimeInterval = 8 * 3600
    /// The content is marked as outdated just before that, so it never stays as `REC` afterwards (RF-7).
    static let staleAfterSeconds: TimeInterval = systemLifetimeSeconds - 5 * 60
    /// Opening the app renews a Live Activity older than this.
    static let renewAfterSeconds: TimeInterval = 3600
    /// Shortest time between two updates caused by clipping (RF-3).
    static let clipUpdateSeconds: TimeInterval = 15
    /// How long the final state stays after the recording stops by itself (RF-5).
    static let stoppedVisibleSeconds: TimeInterval = 30 * 60

    static func content(
        state: RecordingState,
        elapsedSeconds: TimeInterval,
        lastClipSeconds: TimeInterval?,
        now: Date
    ) -> RecordingActivityAttributes.ContentState {
        var phase = RecordingActivityAttributes.Phase.recording
        var reason: RecordingActivityAttributes.Reason?
        if case .paused(let pauseReason) = state {
            phase = .paused
            reason = switch pauseReason {
            case .user: nil
            case .deviceDisconnected: .deviceDisconnected
            case .interruption: .interruption
            case .noAudio: .noAudio
            }
        }
        return RecordingActivityAttributes.ContentState(
            phase: phase,
            reason: reason,
            timerStart: now.addingTimeInterval(-elapsedSeconds),
            elapsedSeconds: elapsedSeconds,
            lastClipSeconds: lastClipSeconds
        )
    }

    /// The question is asked once, when recording is possible and iOS allows Live Activities (RF-8).
    static func showsOffer(
        access: AudioAccessState,
        choice: Bool?,
        isAllowedBySystem: Bool,
        hasActiveRecording: Bool
    ) -> Bool {
        access == .allowed && choice == nil && isAllowedBySystem && !hasActiveRecording
    }

    /// A new clip is shown at once, and then at most every `clipUpdateSeconds`.
    static func shouldUpdateClip(last: TimeInterval?, shown: TimeInterval?, lastUpdate: Date?, now: Date) -> Bool {
        guard let last, last != shown else { return false }
        guard let lastUpdate else { return true }
        return now.timeIntervalSince(lastUpdate) >= clipUpdateSeconds
    }

    /// Whether opening the app during a recording requests a new Live Activity (RF-1, RF-7).
    /// `state` is nil when none could be started yet.
    static func shouldRequest(state: ActivityState?, ageSeconds: TimeInterval) -> Bool {
        switch state {
        case nil, .ended:
            true
        case .dismissed:
            // Before the system limit only the user can have removed it: it does not come back.
            ageSeconds >= systemLifetimeSeconds
        default:
            ageSeconds >= renewAfterSeconds
        }
    }
}
#endif
