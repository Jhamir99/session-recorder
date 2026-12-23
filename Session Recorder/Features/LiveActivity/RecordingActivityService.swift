#if os(iOS)
import ActivityKit
import Foundation
import os
import UIKit

/// ActivityKit boundary: the one Live Activity of the current recording. Failures are only logged; the
/// recording never depends on it (live-activity NFR-1).
@MainActor
final class RecordingActivityService {
    typealias Content = RecordingActivityAttributes.ContentState

    private var activity: Activity<RecordingActivityAttributes>?
    private var requestDate = Date.distantPast
    /// ActivityKit calls run one after another, so an older update never replaces a newer one.
    private var pendingWork: Task<Void, Never>?
    private let logger = Logger(subsystem: "SessionRecorder", category: "LiveActivity")

    init() {
        // Closing the app ends the recording, so the Live Activity must go with it (RF-5). Without a queue, the
        // block runs before the app is terminated.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: nil
        ) { _ in Self.removeAllBeforeTermination() }
    }

    /// Blocks for a moment: the process ends as soon as the notification returns. Runs outside the main actor,
    /// which is the one waiting.
    private nonisolated static func removeAllBeforeTermination() {
        let finished = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            for activity in Activity<RecordingActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            finished.signal()
        }
        _ = finished.wait(timeout: .now() + 2)
    }

    /// The user can turn Live Activities off for the app in iOS Settings.
    static var isAllowedBySystem: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// New recording: replaces anything left from an earlier one.
    func start(_ content: Content) {
        removeAll()
        request(content)
    }

    /// The app is in the foreground with a recording in progress.
    func renewIfNeeded(_ content: Content, now: Date = Date()) {
        guard RecordingActivityLogic.shouldRequest(
            state: activity?.activityState,
            ageSeconds: now.timeIntervalSince(requestDate)
        ) else { return }
        removeAll()
        request(content)
    }

    /// `alert`: lights up the screen, without sound (RF-4).
    func update(_ content: Content, alert: Bool = false) {
        guard let activity else { return }
        let content = ActivityContent(state: content, staleDate: staleDate)
        let alertConfiguration = alert ? AlertConfiguration(
            title: LocalizedStringResource("Recording paused", comment: "Live Activity alert title"),
            body: LocalizedStringResource("Open Session Recorder to check it.", comment: "Live Activity alert text"),
            // There is no "no sound" option, and the sound could reach the mixer: a silent file.
            sound: .named("Silence.wav")
        ) : nil
        enqueue { await activity.update(content, alertConfiguration: alertConfiguration) }
    }

    /// The recording stopped by itself: the final state stays for a while (RF-5).
    func finish(_ content: Content) {
        guard let activity else { return }
        self.activity = nil
        let removalDate = Date().addingTimeInterval(RecordingActivityLogic.stoppedVisibleSeconds)
        enqueue { await activity.end(ActivityContent(state: content, staleDate: nil), dismissalPolicy: .after(removalDate)) }
    }

    /// Removes every Live Activity of the app, also those left by a crash.
    func removeAll() {
        activity = nil
        // Listed now, so that one requested right after this is not removed.
        let activities = Activity<RecordingActivityAttributes>.activities
        guard !activities.isEmpty else { return }
        enqueue {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Waits until ActivityKit received every change so far.
    func waitForPendingWork() async {
        await pendingWork?.value
    }

    private var staleDate: Date {
        requestDate.addingTimeInterval(RecordingActivityLogic.staleAfterSeconds)
    }

    private func request(_ content: Content) {
        guard Self.isAllowedBySystem else { return }
        requestDate = Date()
        do {
            activity = try Activity.request(
                attributes: RecordingActivityAttributes(),
                content: ActivityContent(state: content, staleDate: staleDate)
            )
        } catch {
            logger.error("Cannot start the Live Activity: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func enqueue(_ work: @escaping () async -> Void) {
        let previous = pendingWork
        pendingWork = Task {
            await previous?.value
            await work()
        }
    }
}
#endif
