import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct RecordingLogicTests {
    @Test func audioIsMissingOnlyAfterSeveralSilentChecks() {
        var check = RecordingLogic.AudioArrivalCheck(count: 10)
        #expect(!check.isAudioMissing(count: 10, limit: 3))
        #expect(!check.isAudioMissing(count: 10, limit: 3))
        #expect(check.isAudioMissing(count: 10, limit: 3))
    }

    @Test func arrivingAudioStartsTheCheckAgain() {
        var check = RecordingLogic.AudioArrivalCheck(count: 0)
        #expect(!check.isAudioMissing(count: 0, limit: 2))
        #expect(!check.isAudioMissing(count: 5, limit: 2))
        #expect(!check.isAudioMissing(count: 5, limit: 2))
        #expect(check.isAudioMissing(count: 5, limit: 2))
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
    }

    @Test func defaultQualityPrefers48kHz24Bit() {
        let offered = RecordingLogic.offeredQualities(deviceSupportedRates: [44_100, 48_000, 192_000])
        #expect(offered.count == 4)
        #expect(RecordingLogic.defaultQuality(in: offered) == RecordingQuality(sampleRate: 48_000, bitDepth: 24))
        let only96 = RecordingLogic.offeredQualities(deviceSupportedRates: [96_000])
        #expect(RecordingLogic.defaultQuality(in: only96) == RecordingQuality(sampleRate: 96_000, bitDepth: 24))
    }
}

@MainActor
struct SettingsLogicTests {
    @Test func loweredTimeLimitDoesNotStopALongerRecording() {
        let current = SettingsLogic.effectiveTimeLimit(current: .twoHours, selected: .oneHour, elapsedSeconds: 5400)
        #expect(current == .twoHours)
    }

    @Test func otherTimeLimitChangesApplyAtOnce() {
        #expect(SettingsLogic.effectiveTimeLimit(current: .off, selected: .twoHours, elapsedSeconds: 5400) == .twoHours)
        #expect(SettingsLogic.effectiveTimeLimit(current: .oneHour, selected: .off, elapsedSeconds: 3000) == .off)
    }

    @Test func unchangedTimeLimitStillStops() {
        let limit = SettingsLogic.effectiveTimeLimit(current: .oneHour, selected: .oneHour, elapsedSeconds: 3600)
        #expect(SettingsLogic.isTimeLimitReached(elapsedSeconds: 3600, limit: limit))
    }
}

@MainActor
struct SessionLibraryLogicTests {
    private func info(hours: Double, sampleRate: Double) -> SessionAudioInfo {
        SessionAudioInfo(duration: hours * 3600, format: SessionFormat(channelCount: 2, sampleRate: sampleRate, bitDepth: 24))
    }

    @Test(arguments: [ExportFormat.wav, .aiff])
    func wavAndAIFFAreLimitedTo4GB(format: ExportFormat) {
        let choice = ExportChoice(format: format, aacBitrate: .kbps256)
        #expect(SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 4, sampleRate: 48_000)))
        #expect(!SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 4.2, sampleRate: 48_000)))
        #expect(!SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 2.1, sampleRate: 96_000)))
    }

    @Test(arguments: [ExportFormat.original, .flac, .alac, .aac])
    func otherFormatsHaveNoLimit(format: ExportFormat) {
        let choice = ExportChoice(format: format, aacBitrate: .kbps256)
        #expect(SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 8, sampleRate: 96_000)))
    }

    @Test func renameRejectsDuplicatesIgnoringCase() {
        let names: Set<String> = ["Friday", "Saturday"]
        #expect(SessionLibraryLogic.validateRename("saturday", currentName: "Friday", existingNames: names) == .failure(.duplicate))
        #expect(SessionLibraryLogic.validateRename("friday", currentName: "Friday", existingNames: names) == .success("friday"))
        #expect(SessionLibraryLogic.validateRename("a/b", currentName: "Friday", existingNames: names) == .failure(.invalidCharacters))
    }
}
