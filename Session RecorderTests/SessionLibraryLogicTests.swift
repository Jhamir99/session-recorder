import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct SessionLibraryLogicTests {
    private func info(hours: Double, sampleRate: Double) -> SessionAudioInfo {
        SessionAudioInfo(duration: hours * 3600, format: SessionFormat(channelCount: 2, sampleRate: sampleRate, bitDepth: 24))
    }

    @Test(arguments: ExportFormat.allCases)
    func onlyWAVAndAIFFAreLimitedTo4GB(format: ExportFormat) {
        let choice = ExportChoice(format: format, aacBitrate: .kbps256)
        let isLimited = format == .wav || format == .aiff
        #expect(SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 4, sampleRate: 48_000)))
        #expect(SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 4.2, sampleRate: 48_000)) == !isLimited)
        #expect(SessionLibraryLogic.fitsFormatLimit(choice: choice, info: info(hours: 2.1, sampleRate: 96_000)) == !isLimited)
    }

    @Test func renameTrimsAndRejectsInvalidNames() {
        let names: Set<String> = ["Friday", "Saturday"]
        func rename(_ text: String) -> Result<String, RenameError> {
            SessionLibraryLogic.validateRename(text, currentName: "Friday", existingNames: names)
        }
        #expect(rename(" Sunday ") == .success("Sunday"))
        #expect(rename("friday") == .success("friday"))
        #expect(rename("saturday") == .failure(.duplicate))
        #expect(rename("a/b") == .failure(.invalidCharacters))
        #expect(rename(" ") == .failure(.empty))
    }

    @Test func trimmedNamesAreUnique() {
        #expect(SessionLibraryLogic.trimmedName(for: "Set", existingNames: ["Set"]) == "Set (trimmed)")
        #expect(SessionLibraryLogic.trimmedName(for: "Set", existingNames: ["set (TRIMMED)", "Set (trimmed 2)"]) == "Set (trimmed 3)")
    }

    @Test func trimRangeStaysInsideTheSession() {
        let clamped = SessionLibraryLogic.clampedTrimRange(TrimRange(start: -5, end: 100), duration: 60)
        #expect(clamped == TrimRange(start: 0, end: 60))
        #expect(SessionLibraryLogic.isValidTrim(TrimRange(start: 10, end: 11), duration: 60))
        #expect(!SessionLibraryLogic.isValidTrim(TrimRange(start: 10, end: 10.9), duration: 60))
        #expect(!SessionLibraryLogic.isValidTrim(TrimRange(start: 50, end: 61), duration: 60))
        let frames = SessionLibraryLogic.frameRange(for: TrimRange(start: 1, end: 5), sampleRate: 48_000, totalFrames: 100_000)
        #expect(frames.start == 48_000)
        #expect(frames.count == 52_000)
    }

    @Test func trimZoomStaysInsideTheSession() {
        #expect(SessionLibraryLogic.trimZoomWindow(around: 100, duration: 7200) == 85...115)
        #expect(SessionLibraryLogic.trimZoomWindow(around: 0, duration: 7200) == 0...30)
        #expect(SessionLibraryLogic.trimZoomWindow(around: 7200, duration: 7200) == 7170...7200)
        #expect(SessionLibraryLogic.trimZoomWindow(around: 5, duration: 12) == 0...12)
    }

    /// Repeated steps must change the time shown every time.
    @Test func trimButtonsMoveInWholeTenths() {
        var time: TimeInterval = 10
        var shown: [String] = []
        for _ in 0..<5 {
            time = SessionLibraryLogic.nudgedTrimTime(time, by: 0.1)
            shown.append(SessionLibraryLogic.formatTrimTime(time, locale: Locale(identifier: "en_US")))
        }
        #expect(shown == ["0:10.1", "0:10.2", "0:10.3", "0:10.4", "0:10.5"])
    }

    @Test func adjustingAnEdgeKeepsTheSelectionValid() {
        let detail = SessionDetailViewModel.preview(trimRange: TrimRange(start: 100, end: 200))
        detail.nudgeTrimEdge(by: 1)
        #expect(detail.trimRange == TrimRange(start: 100, end: 200))

        detail.selectTrimEdge(.start)
        #expect(detail.trimZoomWindow == 85...115)
        detail.setTrimTime(112, for: .start, keepsZoom: true)
        #expect(detail.trimZoomWindow == 85...115)
        detail.nudgeTrimEdge(by: -1)
        #expect(detail.trimRange == TrimRange(start: 111, end: 200))
        #expect(detail.trimZoomWindow == 96...126)

        detail.setTrimTime(50, for: .end)
        #expect(detail.trimRange == TrimRange(start: 111, end: 111))
        #expect(detail.trimEdge == .end)
        detail.cancelTrim()
        #expect(detail.trimEdge == nil)
    }

    @Test func sortsByDateAndByName() {
        func item(_ name: String, date: TimeInterval) -> SessionItem {
            SessionItem(url: URL(filePath: "/\(name).caf"), name: name, recordedDate: Date(timeIntervalSince1970: date), fileSizeBytes: 0, audio: .loading)
        }
        let items = [item("Set 10", date: 2), item("Set 2", date: 3), item("Set 1", date: 1)]
        #expect(SettingsLogic.sorted(items, by: .newestFirst).map(\.name) == ["Set 2", "Set 10", "Set 1"])
        #expect(SettingsLogic.sorted(items, by: .oldestFirst).map(\.name) == ["Set 1", "Set 10", "Set 2"])
        #expect(SettingsLogic.sorted(items, by: .name).map(\.name) == ["Set 1", "Set 2", "Set 10"])
    }

    @Test func waveformBarsShowTheHighestPeak() {
        var peaks = [Float](repeating: 0, count: 20)
        peaks[7] = 0.5
        let waveform = WaveformData(peaksPerSecond: 10, peaks: peaks)
        #expect(SessionLibraryLogic.waveformBars(waveform, visible: 0...2, barCount: 4) == [0, 0.5, 0, 0])
        // Zoomed in: more bars than peaks.
        let short = WaveformData(peaksPerSecond: 10, peaks: [0.25, 0.75])
        #expect(SessionLibraryLogic.waveformBars(short, visible: 0...0.2, barCount: 4) == [0.25, 0.25, 0.75, 0.75])
        #expect(SessionLibraryLogic.waveformBars(WaveformData(peaksPerSecond: 10, peaks: []), visible: 0...1, barCount: 2) == [0, 0])
    }

    @Test func formatsPlaybackTimes() {
        #expect(SessionLibraryLogic.formatPlaybackTime(125.9) == "2:05")
        #expect(SessionLibraryLogic.formatPlaybackTime(3735) == "1:02:15")
        #expect(SessionLibraryLogic.formatTrimTime(125.5, locale: Locale(identifier: "en_US")) == "2:05.5")
        #expect(SessionLibraryLogic.formatTrimTime(125.5, locale: Locale(identifier: "es_ES")) == "2:05,5")
    }
}
