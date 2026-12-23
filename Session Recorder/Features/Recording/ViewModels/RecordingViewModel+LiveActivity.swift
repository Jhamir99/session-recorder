import Foundation

/// Keeps the Live Activity in step with the recording (live-activity spec). iPhone/iPad only; on Mac these
/// calls do nothing.
extension RecordingViewModel {
    /// Why the app stopped the recording by itself.
    enum AutomaticStopReason {
        case timeLimit
        case storageFull
        case audioError
    }

    func liveActivityRecordingStarted() {
        #if os(iOS)
        lastClipSeconds = nil
        shownClipSeconds = nil
        lastClipUpdate = nil
        guard isLiveActivityOn else { return }
        liveActivity.start(liveActivityContent())
        #endif
    }

    /// Paused or resumed. Only automatic pauses light up the screen (RF-4).
    func liveActivityStateChanged() {
        #if os(iOS)
        var isAutomaticPause = false
        if case .paused(let reason) = state { isAutomaticPause = reason != .user }
        liveActivity.update(liveActivityContent(), alert: isAutomaticPause)
        #endif
    }

    /// Called every second while a recording exists; updates only when there is a new clip to show (RF-3).
    func updateLiveActivityClip(now: Date = Date()) {
        #if os(iOS)
        guard state.hasActiveRecording, RecordingActivityLogic.shouldUpdateClip(
            last: lastClipSeconds, shown: shownClipSeconds, lastUpdate: lastClipUpdate, now: now
        ) else { return }
        lastClipUpdate = now
        liveActivity.update(liveActivityContent())
        #endif
    }

    /// Call before the recording values are cleared.
    func liveActivityRecordingStopped(reason: AutomaticStopReason?) {
        #if os(iOS)
        if let reason {
            var content = liveActivityContent()
            content.phase = .stopped
            content.reason = switch reason {
            case .timeLimit: .timeLimit
            case .storageFull: .storageFull
            case .audioError: .audioError
            }
            liveActivity.finish(content)
        } else {
            liveActivity.removeAll()
        }
        // Without a recording iOS suspends the app soon: ask for time to finish.
        let endBackgroundWork = beginBackgroundWork()
        Task {
            await liveActivity.waitForPendingWork()
            endBackgroundWork()
        }
        #endif
    }

    /// The app is in the foreground, or the setting changed: starts or renews the Live Activity of the recording (RF-1, RF-7), or
    /// removes what is left of a finished one (RF-5).
    func refreshLiveActivity() {
        #if os(iOS)
        if state.hasActiveRecording, !isCountingDown, isLiveActivityOn {
            liveActivity.renewIfNeeded(liveActivityContent())
        } else {
            liveActivity.removeAll()
        }
        #endif
    }

    #if os(iOS)
    /// There is no recording to show until the countdown ends.
    private var isCountingDown: Bool {
        if case .countdown = state { return true }
        return false
    }

    /// Off until the user chooses (RF-8).
    private var isLiveActivityOn: Bool {
        settingsStore?.settings.liveActivity == true
    }

    private func liveActivityContent() -> RecordingActivityAttributes.ContentState {
        shownClipSeconds = lastClipSeconds
        return RecordingActivityLogic.content(
            state: state,
            elapsedSeconds: recordedSeconds,
            lastClipSeconds: lastClipSeconds,
            now: Date()
        )
    }
    #endif
}
