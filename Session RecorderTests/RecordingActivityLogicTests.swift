#if os(iOS)
import ActivityKit
import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct RecordingActivityLogicTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func theTimeRunsWhileRecordingAndFreezesWhilePaused() {
        let recording = RecordingActivityLogic.content(state: .recording, elapsedSeconds: 90, lastClipSeconds: 12, now: now)
        #expect(recording.phase == .recording)
        #expect(recording.timerStart == now.addingTimeInterval(-90))
        #expect(recording.pauseTime == nil)
        #expect(recording.lastClipSeconds == 12)

        let paused = RecordingActivityLogic.content(state: .paused(.deviceDisconnected), elapsedSeconds: 90, lastClipSeconds: nil, now: now)
        #expect(paused.phase == .paused)
        #expect(paused.reason == .deviceDisconnected)
        #expect(paused.pauseTime == now)

        // A pause made by the user needs no reason.
        #expect(RecordingActivityLogic.content(state: .paused(.user), elapsedSeconds: 90, lastClipSeconds: nil, now: now).reason == nil)
    }

    @Test func clipsAreShownAtOnceAndThenEvery15Seconds() {
        func shouldUpdate(last: TimeInterval?, shown: TimeInterval?, secondsAgo: TimeInterval?) -> Bool {
            RecordingActivityLogic.shouldUpdateClip(
                last: last, shown: shown, lastUpdate: secondsAgo.map { now.addingTimeInterval(-$0) }, now: now
            )
        }
        #expect(!shouldUpdate(last: nil, shown: nil, secondsAgo: nil))
        #expect(shouldUpdate(last: 5, shown: nil, secondsAgo: nil))
        #expect(!shouldUpdate(last: 5, shown: 5, secondsAgo: 60))
        #expect(!shouldUpdate(last: 9, shown: 5, secondsAgo: 4))
        #expect(shouldUpdate(last: 20, shown: 5, secondsAgo: 15))
    }

    @Test func theQuestionIsAskedOnceAndOnlyWhenUseful() {
        func showsOffer(_ access: AudioAccessState = .allowed, choice: Bool? = nil, allowed: Bool = true, recording: Bool = false) -> Bool {
            RecordingActivityLogic.showsOffer(access: access, choice: choice, isAllowedBySystem: allowed, hasActiveRecording: recording)
        }
        #expect(showsOffer())
        #expect(!showsOffer(.notAsked))
        #expect(!showsOffer(.denied))
        #expect(!showsOffer(choice: false))
        #expect(!showsOffer(choice: true))
        #expect(!showsOffer(allowed: false))
        #expect(!showsOffer(recording: true))
    }

    @Test func theChoiceIsSavedAndMissingInOlderSettings() throws {
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).liveActivity == nil)
        var settings = AppSettings()
        settings.liveActivity = false
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).liveActivity == false)
    }

    @Test func openingTheAppRenewsItUnlessTheUserRemovedIt() {
        let hour: TimeInterval = 3600
        #expect(RecordingActivityLogic.shouldRequest(state: nil, ageSeconds: 0))
        #expect(!RecordingActivityLogic.shouldRequest(state: .active, ageSeconds: 60))
        #expect(RecordingActivityLogic.shouldRequest(state: .active, ageSeconds: 2 * hour))
        #expect(RecordingActivityLogic.shouldRequest(state: .ended, ageSeconds: 8 * hour))
        #expect(!RecordingActivityLogic.shouldRequest(state: .dismissed, ageSeconds: 2 * hour))
        #expect(RecordingActivityLogic.shouldRequest(state: .dismissed, ageSeconds: 12 * hour))
    }
}
#endif
