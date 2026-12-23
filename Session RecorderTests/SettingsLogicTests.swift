import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct SettingsLogicTests {
    @Test func changedTimeLimitAppliesUnlessAlreadyPassed() {
        // Lowering it below the recorded time must not stop the recording.
        #expect(SettingsLogic.effectiveTimeLimit(current: .twoHours, selected: .oneHour, elapsedSeconds: 5400) == .twoHours)
        #expect(SettingsLogic.effectiveTimeLimit(current: .off, selected: .twoHours, elapsedSeconds: 5400) == .twoHours)
        #expect(SettingsLogic.effectiveTimeLimit(current: .oneHour, selected: .off, elapsedSeconds: 3000) == .off)
        // An unchanged limit still stops it.
        let unchanged = SettingsLogic.effectiveTimeLimit(current: .oneHour, selected: .oneHour, elapsedSeconds: 3600)
        #expect(SettingsLogic.isTimeLimitReached(elapsedSeconds: 3600, limit: unchanged))
        #expect(!SettingsLogic.isTimeLimitReached(elapsedSeconds: 3599, limit: unchanged))
    }

    @Test func fadesStartAndEndInSilence() {
        #expect(SettingsLogic.fadeFrames(.short, sampleRate: 48_000) == 960)
        #expect(SettingsLogic.fadeGain(frameIndex: 0, rampLength: 101, fadingIn: true) == 0)
        #expect(SettingsLogic.fadeGain(frameIndex: 50, rampLength: 101, fadingIn: true) == 0.5)
        #expect(SettingsLogic.fadeGain(frameIndex: 100, rampLength: 101, fadingIn: true) == 1)
        #expect(SettingsLogic.fadeGain(frameIndex: 0, rampLength: 101, fadingIn: false) == 1)
        #expect(SettingsLogic.fadeGain(frameIndex: 100, rampLength: 101, fadingIn: false) == 0)
        #expect(SettingsLogic.fadeGain(frameIndex: 0, rampLength: 0, fadingIn: true) == 1)
    }

    @Test func prefixIsTrimmedAndValidated() {
        #expect(SettingsLogic.validatePrefix("  Live set ") == .success("Live set"))
        #expect(SettingsLogic.validatePrefix("  ") == .failure(.empty))
        #expect(SettingsLogic.validatePrefix("a:b") == .failure(.invalidCharacters))
        #expect(SettingsLogic.validatePrefix(String(repeating: "a", count: 30)) == .success(String(repeating: "a", count: 30)))
        #expect(SettingsLogic.validatePrefix(String(repeating: "a", count: 31)) == .failure(.tooLong))
    }

    @Test func peakHoldKeepsTheHighestPeak() {
        let start = Date(timeIntervalSince1970: 1000)
        let held = SettingsLogic.HeldPeak(value: 0.8, since: start)
        func next(_ peak: Float, after seconds: TimeInterval, hold: PeakHold) -> Float? {
            SettingsLogic.heldPeak(previous: held, peak: peak, now: start.addingTimeInterval(seconds), hold: hold)?.value
        }
        #expect(next(0.2, after: 0.5, hold: .oneSecond) == 0.8)
        #expect(next(0.9, after: 0.5, hold: .oneSecond) == 0.9)
        #expect(next(0.2, after: 1, hold: .oneSecond) == 0.2)
        #expect(next(0.2, after: 60, hold: .untilReset) == 0.8)
        #expect(next(0.2, after: 0.5, hold: .off) == nil)
    }

    @Test func countdownAcceptsZeroToSixtySeconds() {
        #expect(SettingsLogic.countdownSeconds(from: "0") == 0)
        #expect(SettingsLogic.countdownSeconds(from: " 12 ") == 12)
        #expect(SettingsLogic.countdownSeconds(from: "75") == 60)
        for invalid in ["", "abc", "-3", "2.5"] {
            #expect(SettingsLogic.countdownSeconds(from: invalid) == nil)
        }
    }

    @Test func savedCountdownIsLimitedAndDefaultsToThreeSeconds() throws {
        func countdown(_ json: String) throws -> Int {
            try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).countdownSeconds
        }
        #expect(try countdown("{}") == 3)
        #expect(try countdown(#"{"countdownSeconds":0}"#) == 0)
        #expect(try countdown(#"{"countdownSeconds":600}"#) == 60)
    }

    /// Settings saved by an older or newer version must never fail or reset the rest.
    @Test func unknownOrMissingSettingsUseDefaults() throws {
        let json = #"{"meterStyle":"leds","timeLimit":"twoHours","futureSetting":1}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        var expected = AppSettings.defaults
        expected.timeLimit = .twoHours
        #expect(settings == expected)
    }

    @Test func savedSettingsAreReadBack() throws {
        var settings = AppSettings()
        settings.namePrefix = "Live"
        settings.keepScreenOn = false
        settings.countdownSeconds = 10
        settings.exportDefault = .fixed(ExportChoice(format: .aac, aacBitrate: .kbps192))
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }
}
