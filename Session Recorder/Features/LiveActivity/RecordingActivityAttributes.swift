#if os(iOS)
import ActivityKit
import Foundation

/// What the recording Live Activity shows (live-activity RF-2). Compiled into the app and the widget extension.
nonisolated struct RecordingActivityAttributes: ActivityAttributes {
    /// Opens the Record tab when the Live Activity is tapped (RF-6).
    static let recordTabURL = URL(string: "sessionrecorder://record")

    nonisolated enum Phase: String, Codable, Hashable {
        case recording
        case paused
        /// Stopped by the app, not by the user (RF-5).
        case stopped
    }

    /// Why the recording paused or stopped by itself.
    nonisolated enum Reason: String, Codable, Hashable {
        case deviceDisconnected
        case interruption
        case noAudio
        case timeLimit
        case storageFull
        case audioError
    }

    nonisolated struct ContentState: Codable, Hashable {
        var phase: Phase
        var reason: Reason?
        /// Date at which the elapsed time would be zero, so the system counts without updates (NFR-2).
        var timerStart: Date
        /// Recorded time when this content was created: the frozen value while paused or stopped.
        var elapsedSeconds: TimeInterval
        /// Recorded time of the most recent clip; nil when it never clipped (RF-3).
        var lastClipSeconds: TimeInterval?

        /// Nil while the time runs.
        var pauseTime: Date? {
            phase == .recording ? nil : timerStart.addingTimeInterval(elapsedSeconds)
        }

        /// Long enough for any recording; the system needs an end date.
        var timerInterval: ClosedRange<Date> {
            timerStart...timerStart.addingTimeInterval(7 * 24 * 3600)
        }
    }
}
#endif
