import ActivityKit
import SwiftUI
import WidgetKit

/// The recording on the Lock Screen and in the Dynamic Island (live-activity RF-2).
struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 6) {
                if context.isStale {
                    OutdatedText()
                } else {
                    HStack {
                        StateBadge(content: context.state)
                        Spacer()
                        ElapsedTime(content: context.state)
                            .font(.title.weight(.semibold))
                    }
                    DetailText(content: context.state)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .accessibilityElement(children: .combine)
            .widgetURL(RecordingActivityAttributes.recordTabURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !context.isStale {
                        StateBadge(content: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale {
                        ElapsedTime(content: context.state)
                            .font(.title3.weight(.semibold))
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        OutdatedText()
                    } else {
                        DetailText(content: context.state)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } compactLeading: {
                StateIcon(content: context.state, isStale: context.isStale)
            } compactTrailing: {
                CompactTime(content: context.state, isStale: context.isStale)
            } minimal: {
                StateIcon(content: context.state, isStale: context.isStale)
            }
            .widgetURL(RecordingActivityAttributes.recordTabURL)
            .keylineTint(context.state.tint)
        }
    }
}

private extension RecordingActivityAttributes.ContentState {
    var tint: Color {
        switch phase {
        case .recording: .red
        case .paused: .orange
        case .stopped: .gray
        }
    }

    var symbolName: String {
        switch phase {
        case .recording: "record.circle.fill"
        case .paused: "pause.circle.fill"
        case .stopped: "stop.circle.fill"
        }
    }
}

/// Icon and `REC`/`PAUSED`, as in the app.
private struct StateBadge: View {
    let content: RecordingActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: content.symbolName)
                .accessibilityHidden(true)
            switch content.phase {
            case .recording: Text(verbatim: "REC")
            case .paused: Text("PAUSED", comment: "Recording state badge")
            case .stopped: Text("STOPPED", comment: "Live Activity state badge")
            }
        }
        .font(.headline.weight(.bold))
        .foregroundStyle(content.tint)
    }
}

/// Compact and minimal: only the state. While recording, a clip changes the shape (RF-3).
private struct StateIcon: View {
    let content: RecordingActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Image(systemName: symbolName)
            .foregroundStyle(isStale ? .gray : content.tint)
            .accessibilityLabel(label)
    }

    private var hasClipMark: Bool {
        content.phase == .recording && content.lastClipSeconds != nil
    }

    private var symbolName: String {
        if isStale { return "questionmark.circle" }
        return hasClipMark ? "exclamationmark.triangle.fill" : content.symbolName
    }

    private var label: Text {
        if isStale { return Text("No longer updated. Open the app to check the recording.", comment: "Live Activity") }
        switch content.phase {
        case .recording:
            return hasClipMark
                ? Text("Recording, clipped", comment: "VoiceOver: Live Activity state")
                : Text("Recording", comment: "VoiceOver: Live Activity state")
        case .paused: return Text("Recording paused", comment: "VoiceOver: Live Activity state")
        case .stopped: return Text("Recording stopped", comment: "VoiceOver: Live Activity state")
        }
    }
}

/// Counts by itself while recording and stays frozen otherwise.
private struct ElapsedTime: View {
    let content: RecordingActivityAttributes.ContentState

    var body: some View {
        Text(timerInterval: content.timerInterval, pauseTime: content.pauseTime, countsDown: false, showsHours: true)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}

/// Hidden when the Dynamic Island has less room (RF-2).
private struct CompactTime: View {
    let content: RecordingActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedInWidth

    var body: some View {
        if !isLimitedInWidth, !isStale {
            ElapsedTime(content: content)
                .font(.caption.weight(.semibold))
                .minimumScaleFactor(0.8)
                // Timer text takes all the width it is offered.
                .frame(maxWidth: 52)
        }
    }
}

/// Why it paused or stopped, and whether it clipped.
private struct DetailText: View {
    let content: RecordingActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let reason = content.reason {
                Text(Self.text(for: reason))
            }
            if let lastClipSeconds = content.lastClipSeconds {
                HStack(spacing: 6) {
                    Text(verbatim: "CLIP")
                        .fontWeight(.bold)
                        .foregroundStyle(.red)
                    Text("Last clip at \(Self.format(lastClipSeconds))", comment: "Live Activity: recorded time of the most recent clip")
                }
            } else if content.reason == nil {
                Text("No clipping", comment: "Live Activity")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private static func text(for reason: RecordingActivityAttributes.Reason) -> String {
        switch reason {
        case .deviceDisconnected: String(localized: "Audio device disconnected", comment: "Live Activity")
        case .interruption: String(localized: "Paused by a call or another app", comment: "Live Activity")
        case .noAudio: String(localized: "No audio is arriving", comment: "Live Activity")
        case .timeLimit: String(localized: "Time limit reached", comment: "Live Activity")
        case .storageFull: String(localized: "Storage is full", comment: "Live Activity")
        case .audioError: String(localized: "Audio error", comment: "Live Activity")
        }
    }

    /// `H:MM:SS`, as in the app.
    private static func format(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .hourMinuteSecond))
    }
}

/// iOS is about to end the Live Activity, or already did (RF-7).
private struct OutdatedText: View {
    var body: some View {
        Text("No longer updated. Open the app to check the recording.", comment: "Live Activity")
            .font(.subheadline.weight(.medium))
    }
}

#Preview("Lock Screen", as: .content, using: RecordingActivityAttributes()) {
    RecordingLiveActivity()
} contentStates: {
    RecordingActivityAttributes.ContentState(phase: .recording, timerStart: .now.addingTimeInterval(-6452), elapsedSeconds: 6452)
    RecordingActivityAttributes.ContentState(phase: .recording, timerStart: .now.addingTimeInterval(-6452), elapsedSeconds: 6452, lastClipSeconds: 4324)
    RecordingActivityAttributes.ContentState(phase: .paused, reason: .deviceDisconnected, timerStart: .now.addingTimeInterval(-6452), elapsedSeconds: 6452)
    RecordingActivityAttributes.ContentState(phase: .stopped, reason: .timeLimit, timerStart: .now.addingTimeInterval(-7200), elapsedSeconds: 7200)
}
