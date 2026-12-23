import AVFoundation
import Foundation
import os

/// Session files on disk (plan §4; storage decision approved 2026-11-12):
/// - `Documents/Sessions/<session name>.caf`: saved sessions (later visible in Files/Finder).
/// - `Application Support/InProgress/<start date>.caf`: the recording in progress; moved to Sessions on stop.
///   The start date in its name lets an interrupted recording be recovered without extra persisted state.
final class SessionFileStore {
    nonisolated static let fileExtension = "caf"
    /// `Documents/Sessions/`: finished sessions (also listed by the session library).
    nonisolated static var defaultSessionsDirectory: URL {
        URL.documentsDirectory.appending(path: "Sessions", directoryHint: .isDirectory)
    }

    let sessionsDirectory: URL
    let inProgressDirectory: URL
    private let fileManager = FileManager.default

    /// Directories can be injected for checks outside the app.
    init(sessionsDirectory: URL? = nil, inProgressDirectory: URL? = nil) {
        self.sessionsDirectory = sessionsDirectory ?? Self.defaultSessionsDirectory
        self.inProgressDirectory = inProgressDirectory
            ?? URL.applicationSupportDirectory.appending(path: "InProgress", directoryHint: .isDirectory)
    }

    // MARK: Recording (RF-3)

    /// Creates the in-progress CAF file (linear PCM at `quality`) and returns its writer.
    func createRecording(startDate: Date, quality: RecordingQuality, channelCount: Int) throws -> RecordingFileWriter {
        try fileManager.createDirectory(at: inProgressDirectory, withIntermediateDirectories: true)
        let url = inProgressDirectory
            .appending(path: Self.inProgressFileName(for: startDate))
            .appendingPathExtension(Self.fileExtension)
        return try RecordingFileWriter(url: url, quality: quality, channelCount: channelCount)
    }

    /// Where a finished recording was saved.
    nonisolated struct SavedRecording: Sendable {
        let name: String
        /// The chosen folder could not be used, so it went to the App Folder (sessions-folder RF-5).
        let usedAppFolderInstead: Bool
    }

    /// Moves a finished recording to `directory` (sessions-folder RF-4) with a unique date-based name (RF-6).
    /// If that fails (full, read-only or disconnected folder) it goes to `appFolder`. Throws only when neither
    /// works; the recording then stays where it is. Can copy several GB between volumes: run off the main thread.
    nonisolated static func save(
        _ url: URL,
        startDate: Date,
        prefix: String,
        directory: URL,
        appFolder: URL
    ) throws -> SavedRecording {
        do {
            return SavedRecording(name: try move(url, startDate: startDate, prefix: prefix, to: directory), usedAppFolderInstead: false)
        } catch {
            guard directory.standardizedFileURL != appFolder.standardizedFileURL else { throw error }
            Logger(subsystem: "SessionRecorder", category: "SessionFiles")
                .error("Cannot save in the chosen folder: \(error.localizedDescription, privacy: .public)")
            return SavedRecording(name: try move(url, startDate: startDate, prefix: prefix, to: appFolder), usedAppFolderInstead: true)
        }
    }

    nonisolated private static func move(_ url: URL, startDate: Date, prefix: String, to folder: URL) throws -> String {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        func destination() -> (name: String, url: URL) {
            let name = RecordingLogic.sessionName(
                prefix: prefix,
                startDate: startDate,
                calendar: .current,
                existingNames: existingSessionNames(in: folder)
            )
            return (name, folder.appending(path: name).appendingPathExtension(fileExtension))
        }
        if isSameVolume(url, folder) {
            let target = destination()
            try fileManager.moveItem(at: url, to: target.url)
            return target.name
        }
        // Another volume: copy under a hidden name first, so a partial copy never looks like a session.
        let temporary = folder.appending(path: temporaryPrefix + UUID().uuidString).appendingPathExtension(fileExtension)
        do {
            try fileManager.copyItem(at: url, to: temporary)
            let target = destination()
            try fileManager.moveItem(at: temporary, to: target.url)
            // The session is safe now; if this fails, the recording is recovered again on the next launch.
            try? fileManager.removeItem(at: url)
            return target.name
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    /// Hidden name of a copy in progress; the library does not list it.
    nonisolated private static let temporaryPrefix = ".saving-"

    /// False when it cannot be determined: copying first is always safe.
    nonisolated private static func isSameVolume(_ first: URL, _ second: URL) -> Bool {
        guard let firstID = try? first.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier,
              let secondID = try? second.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier else { return false }
        return firstID.isEqual(secondID)
    }

    // MARK: Recovery (RF-8, NFR-4)

    /// Recordings left in progress by a terminated app or a failed save, oldest first. Read at launch, before
    /// any new recording starts, so a recording in progress is never in the list.
    func interruptedRecordings() -> [URL] {
        let urls = (try? fileManager.contentsOfDirectory(at: inProgressDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == Self.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Saves `urls` (see `interruptedRecordings`) as sessions and deletes empty ones. Run off the main thread.
    nonisolated static func recover(
        _ urls: [URL],
        prefix: String,
        directory: URL,
        appFolder: URL
    ) -> (saved: [SavedRecording], failedCount: Int) {
        removeUnfinishedCopies(in: directory)
        var saved: [SavedRecording] = []
        var failedCount = 0
        for url in urls {
            guard hasAudio(at: url) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            let startDate = startDate(fromInProgressFileName: url.deletingPathExtension().lastPathComponent)
                ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate)
                ?? Date()
            do {
                saved.append(try save(url, startDate: startDate, prefix: prefix, directory: directory, appFolder: appFolder))
            } catch {
                failedCount += 1
                Logger(subsystem: "SessionRecorder", category: "SessionFiles")
                    .error("Cannot recover \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return (saved, failedCount)
    }

    /// Copies interrupted by a termination; their recordings are still in progress and are saved again.
    nonisolated private static func removeUnfinishedCopies(in folder: URL) {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in urls where url.lastPathComponent.hasPrefix(temporaryPrefix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// A file that cannot be opened is kept (treated as audio) so nothing recorded is ever deleted.
    nonisolated private static func hasAudio(at url: URL) -> Bool {
        guard let file = try? AVAudioFile(forReading: url) else { return true }
        return file.length > 0
    }

    // MARK: Storage (RF-4, RF-8)

    /// Free bytes on the volume that holds the sessions.
    func freeBytes() -> Int64 {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? URL.documentsDirectory.resourceValues(forKeys: keys) else { return 0 }
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        return Int64(values.volumeAvailableCapacity ?? 0)
    }

    // MARK: Names

    nonisolated private static func existingSessionNames(in folder: URL) -> Set<String> {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(urls.map { $0.deletingPathExtension().lastPathComponent })
    }

    /// Local time with seconds, e.g. `2026-11-11T22-30-05` (no `:` in file names).
    nonisolated private static func makeInProgressFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return formatter
    }

    nonisolated static func inProgressFileName(for startDate: Date) -> String {
        makeInProgressFormatter().string(from: startDate)
    }

    nonisolated static func startDate(fromInProgressFileName name: String) -> Date? {
        makeInProgressFormatter().date(from: name)
    }
}

/// Writes Float32 non-interleaved buffers to a CAF file as linear PCM at the recording quality.
/// Used from the capture queue (not the main actor); counters can be read from any thread.
nonisolated final class RecordingFileWriter: @unchecked Sendable {
    let url: URL
    let quality: RecordingQuality
    let channelCount: Int
    /// Format of the buffers passed to `write` (the file converts them to integer PCM).
    let processingFormat: AVAudioFormat

    private let file: AVAudioFile
    private let lock = NSLock()
    private var writtenFrames: AVAudioFramePosition = 0

    init(url: URL, quality: RecordingQuality, channelCount: Int) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: quality.sampleRate,
            AVNumberOfChannelsKey: channelCount,
            AVLinearPCMBitDepthKey: quality.bitDepth,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        self.url = url
        self.quality = quality
        self.channelCount = channelCount
        processingFormat = file.processingFormat
    }

    /// `buffer` must match `processingFormat` (Float32 non-interleaved, recording rate and channel count).
    func write(_ buffer: AVAudioPCMBuffer) throws {
        try file.write(from: buffer)
        lock.withLock { writtenFrames += AVAudioFramePosition(buffer.frameLength) }
    }

    var framesWritten: AVAudioFramePosition {
        lock.withLock { writtenFrames }
    }

    /// Recorded time; paused time is never written, so it is excluded (RF-4).
    var elapsedSeconds: TimeInterval {
        Double(framesWritten) / quality.sampleRate
    }

    /// Audio data size (header excluded, a few KB).
    var fileSizeBytes: Int64 {
        Int64(framesWritten) * Int64(quality.bitDepth / 8) * Int64(channelCount)
    }

    /// Flushes and closes the file; call before moving it.
    func close() {
        file.close()
    }
}
