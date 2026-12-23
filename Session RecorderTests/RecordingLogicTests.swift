import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct RecordingLogicTests {
    @Test func qualityUsesTheSavedOneOrTheBestDefault() {
        let offered = RecordingLogic.offeredQualities(deviceSupportedRates: [44_100, 48_000, 192_000])
        let saved = RecordingQuality(sampleRate: 44_100, bitDepth: 16)
        #expect(offered.count == 4)
        #expect(RecordingLogic.resolveQuality(saved: saved, offered: offered) == saved)
        #expect(RecordingLogic.resolveQuality(saved: nil, offered: offered) == RecordingQuality(sampleRate: 48_000, bitDepth: 24))

        // The saved quality is not offered by this device.
        let only96 = RecordingLogic.offeredQualities(deviceSupportedRates: [96_000])
        #expect(RecordingLogic.resolveQuality(saved: saved, offered: only96) == RecordingQuality(sampleRate: 96_000, bitDepth: 24))

        // No allowed rate: recorded at 48 kHz with conversion.
        let converted = RecordingLogic.offeredQualities(deviceSupportedRates: [8_000])
        #expect(RecordingLogic.defaultQuality(in: converted) == RecordingQuality(sampleRate: 48_000, bitDepth: 24))
    }

    @Test func startNeedsPermissionSourceAndStorage() {
        #expect(RecordingLogic.startError(permission: .denied, hasValidSource: true, remainingSeconds: 3600) == .permissionRequired)
        #expect(RecordingLogic.startError(permission: .granted, hasValidSource: false, remainingSeconds: 3600) == .noValidSource)
        #expect(RecordingLogic.startError(permission: .granted, hasValidSource: true, remainingSeconds: 59) == .notEnoughStorage)
        #expect(RecordingLogic.startError(permission: .granted, hasValidSource: true, remainingSeconds: 60) == nil)
    }

    @Test func storageWarnsOnceAndThenStops() {
        #expect(RecordingLogic.storageDecision(remainingSeconds: 601, warningAlreadyShown: false) == .none)
        #expect(RecordingLogic.storageDecision(remainingSeconds: 600, warningAlreadyShown: false) == .warn)
        #expect(RecordingLogic.storageDecision(remainingSeconds: 600, warningAlreadyShown: true) == .none)
        #expect(RecordingLogic.storageDecision(remainingSeconds: 60, warningAlreadyShown: true) == .stop)
        #expect(RecordingLogic.storageDecision(remainingSeconds: 1800, warningAlreadyShown: false, warningSeconds: 1800) == .warn)
    }

    @Test func remainingTimeFollowsTheQuality() {
        let bytesPerSecond = RecordingLogic.bytesPerSecond(quality: RecordingQuality(sampleRate: 48_000, bitDepth: 24), channelCount: 2)
        #expect(bytesPerSecond == 288_000)
        #expect(RecordingLogic.remainingSeconds(freeBytes: 288_000 * 90, bytesPerSecond: bytesPerSecond) == 90)
        #expect(RecordingLogic.remainingSeconds(freeBytes: 1000, bytesPerSecond: 0) == 0)
    }

    /// The library reads the date back from the name when the file has no creation date.
    @Test func sessionNameIsUniqueAndKeepsTheDate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 9, minute: 3, second: 7)))
        let first = RecordingLogic.sessionName(startDate: date, calendar: calendar, existingNames: [])
        let third = RecordingLogic.sessionName(startDate: date, calendar: calendar, existingNames: [first, first + " (2)"])
        #expect(first == "Session 2026-12-05 09.03.07")
        #expect(third == first + " (3)")
        #expect(SessionLibraryLogic.dateFromDefaultName(first, calendar: calendar) == date)
        #expect(SessionLibraryLogic.dateFromDefaultName(third, calendar: calendar) == date)
        #expect(SessionLibraryLogic.dateFromDefaultName("Friday", calendar: calendar) == nil)
    }

    @Test func missingAudioNeedsSeveralChecksInARow() {
        /// Result of each check for a sequence of buffer counts.
        func missing(counts: [Int], from start: Int, limit: Int) -> [Bool] {
            var check = RecordingLogic.AudioArrivalCheck(count: start)
            return counts.map { check.isAudioMissing(count: $0, limit: limit) }
        }
        #expect(missing(counts: [10, 10, 10], from: 10, limit: 3) == [false, false, true])
        // Arriving audio starts the check again.
        #expect(missing(counts: [0, 5, 5, 5], from: 0, limit: 2) == [false, false, false, true])
    }

    @Test func resumeNeedsAPausedRecordingAndItsDevice() {
        #expect(RecordingLogic.canResume(state: .paused(.interruption), isRecordingDeviceConnected: true))
        #expect(!RecordingLogic.canResume(state: .paused(.deviceDisconnected), isRecordingDeviceConnected: false))
        #expect(!RecordingLogic.canResume(state: .recording, isRecordingDeviceConnected: true))
        #expect(!RecordingLogic.canResume(state: .idle, isRecordingDeviceConnected: true))
    }

    @Test func metersUseADecibelScale() {
        #expect(RecordingLogic.meterValue(peak: 0) == 0)
        #expect(RecordingLogic.meterValue(peak: 0.0001) == 0)
        #expect(abs(RecordingLogic.meterValue(peak: 0.0316228) - 0.5) < 0.001)
        #expect(RecordingLogic.meterValue(peak: 2) == 1)
    }

    @Test func clipIndicatorStaysTwoSeconds() {
        let clip = Date(timeIntervalSince1970: 1000)
        #expect(RecordingLogic.isClipIndicatorVisible(lastClipDate: clip, now: clip.addingTimeInterval(1.9)))
        #expect(!RecordingLogic.isClipIndicatorVisible(lastClipDate: clip, now: clip.addingTimeInterval(2)))
        #expect(!RecordingLogic.isClipIndicatorVisible(lastClipDate: nil, now: clip))
    }
}
