import AVFoundation
import Foundation
import Testing
@testable import Session_Recorder

/// Listing, renaming, trimming and exporting real audio files in a temporary folder (session-library RF-1–RF-6).
@MainActor
struct SessionLibraryStoreTests {
    private let temporary: TemporaryFolder
    private let store: SessionLibraryStore
    private var sessions: URL { store.sessionsDirectory }

    init() throws {
        temporary = try TemporaryFolder()
        store = SessionLibraryStore(sessionsDirectory: temporary.folder("Sessions"))
    }

    private func audioInfo(_ url: URL) throws -> SessionAudioInfo {
        guard case .readable(let info) = SessionLibraryStore.readAudioState(at: url) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return info
    }

    @Test func listsOnlySessionsAndICloudPlaceholders() throws {
        _ = try TestAudio.makeSession(named: "Friday", in: sessions, frames: 4800)
        for name in ["Notes.txt", ".saving-1.caf", ".Saturday.caf.icloud"] {
            try Data("x".utf8).write(to: sessions.appending(path: name))
        }
        let items = store.listSessions()
        #expect(Set(items.map(\.name)) == ["Friday", "Saturday"])
        #expect(items.first { $0.name == "Friday" }?.audio == .loading)
        #expect(items.first { $0.name == "Saturday" }?.audio == .notDownloaded)
    }

    @Test func readsTheFormatAndDetectsDamagedFiles() throws {
        let url = try TestAudio.makeSession(named: "Friday", in: sessions, frames: 44_100, sampleRate: 44_100, bitDepth: 16)
        #expect(try audioInfo(url) == SessionAudioInfo(duration: 1, format: SessionFormat(channelCount: 2, sampleRate: 44_100, bitDepth: 16)))
        let damaged = sessions.appending(path: "Damaged.caf")
        try Data("not audio".utf8).write(to: damaged)
        #expect(SessionLibraryStore.readAudioState(at: damaged) == .unreadable)
    }

    @Test func renameKeepsTheAudioAlsoWhenOnlyTheCaseChanges() throws {
        let url = try TestAudio.makeSession(named: "friday", in: sessions, frames: 4800)
        let upper = try store.rename(url, to: "Friday")
        #expect(store.existingNames() == ["Friday"])
        let renamed = try store.rename(upper, to: "Closing set")
        #expect(store.existingNames() == ["Closing set"])
        #expect(try TestAudio.read(renamed) == TestAudio.expectedSamples(frames: 0..<4800))
    }

    @Test func trimCopiesTheExactSamples() throws {
        let url = try TestAudio.makeSession(named: "Friday", in: sessions)
        let date = Date(timeIntervalSince1970: 1_794_700_000)
        let trimmed = try store.trim(url, range: TrimRange(start: 0.25, end: 0.75), newName: "Friday (trimmed)", recordedDate: date)
        #expect(try TestAudio.read(trimmed) == TestAudio.expectedSamples(frames: 12_000..<36_000))
        #expect(try audioInfo(trimmed).format == audioInfo(url).format)
        #expect(store.listSessions().first { $0.name == "Friday (trimmed)" }?.recordedDate == date)
        // The original is not changed.
        #expect(try TestAudio.read(url) == TestAudio.expectedSamples(frames: 0..<48_000))
    }

    @Test(arguments: [ExportFormat.original, .wav, .aiff, .flac, .alac])
    func losslessExportsKeepEverySample(format: ExportFormat) throws {
        let url = try TestAudio.makeSession(named: "Friday", in: sessions)
        let service = SessionExportService(exportRoot: temporary.folder("Export"))
        let exported = try service.export(url, name: "Friday", choice: ExportChoice(format: format, aacBitrate: .kbps256), info: audioInfo(url))
        #expect(exported.lastPathComponent == "Friday.\(format.fileExtension)")
        #expect(try AVAudioFile(forReading: exported).fileFormat.sampleRate == 48_000)
        #expect(try TestAudio.read(exported) == TestAudio.expectedSamples(frames: 0..<48_000))
        service.removeExport(exported)
        #expect(!fileExists(exported))
    }

    @Test func aacExportOf96kHzIsConvertedTo48kHz() throws {
        let url = try TestAudio.makeSession(named: "Friday", in: sessions, frames: 96_000, sampleRate: 96_000)
        let service = SessionExportService(exportRoot: temporary.folder("Export"))
        let exported = try service.export(url, name: "Friday", choice: ExportChoice(format: .aac, aacBitrate: .kbps256), info: audioInfo(url))
        let file = try AVAudioFile(forReading: exported)
        #expect(file.fileFormat.sampleRate == 48_000)
        #expect(abs(Double(file.length) / 48_000 - 1) < 0.1)
    }

    @Test func waveformFollowsTheAudioAndIsCached() throws {
        let url = try TestAudio.makeSession(named: "Friday", in: sessions)
        let cache = temporary.folder("Waveforms")
        let service = WaveformService(cacheDirectory: cache)
        let waveform = try service.waveform(for: url)
        #expect(waveform.peaks.count == 10)
        #expect(waveform.duration == 1)
        let cached = try service.waveform(for: url)
        #expect(cached.peaks == waveform.peaks.map { SessionLibraryLogic.peak(fromQuantized: SessionLibraryLogic.quantizedPeak($0)) })
        service.removeCache(for: url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path(percentEncoded: false)).isEmpty)
    }
}
