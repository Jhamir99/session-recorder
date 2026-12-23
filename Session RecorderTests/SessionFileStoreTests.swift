import AVFoundation
import Foundation
import Testing
@testable import Session_Recorder

/// Saving and recovering recordings in temporary folders (recording RF-6, RF-8; sessions-folder RF-5).
@MainActor
final class SessionFileStoreTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "StoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var appFolder: URL { root.appending(path: "App", directoryHint: .isDirectory) }
    private var chosenFolder: URL { root.appending(path: "Chosen", directoryHint: .isDirectory) }
    private var store: SessionFileStore {
        SessionFileStore(sessionsDirectory: appFolder, inProgressDirectory: root.appending(path: "InProgress", directoryHint: .isDirectory))
    }

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeRecording(startDate: Date, frames: AVAudioFrameCount = 4800) throws -> URL {
        let writer = try store.createRecording(startDate: startDate, quality: RecordingQuality(sampleRate: 48_000, bitDepth: 24), channelCount: 2)
        if frames > 0 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: writer.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            try writer.write(buffer)
        }
        writer.close()
        return writer.url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    /// A file where the folder should be makes it impossible to save there.
    private func blockFolder(_ url: URL) throws {
        try Data("x".utf8).write(to: root.appending(path: url.lastPathComponent))
    }

    @Test func savesInTheChosenFolder() throws {
        let url = try makeRecording(startDate: .now)
        let saved = try SessionFileStore.save(url, startDate: .now, prefix: "Set", directory: chosenFolder, appFolder: appFolder)
        #expect(!saved.usedAppFolderInstead)
        #expect(saved.name.hasPrefix("Set "))
        #expect(exists(chosenFolder.appending(path: saved.name + ".caf")))
        #expect(!exists(url))
    }

    @Test func fallsBackToTheAppFolder() throws {
        try blockFolder(chosenFolder)
        let url = try makeRecording(startDate: .now)
        let saved = try SessionFileStore.save(url, startDate: .now, prefix: "Set", directory: chosenFolder, appFolder: appFolder)
        #expect(saved.usedAppFolderInstead)
        #expect(exists(appFolder.appending(path: saved.name + ".caf")))
    }

    @Test func keepsTheRecordingWhenNoFolderWorks() throws {
        try blockFolder(chosenFolder)
        try blockFolder(appFolder)
        let url = try makeRecording(startDate: .now)
        #expect(throws: (any Error).self) {
            try SessionFileStore.save(url, startDate: .now, prefix: "Set", directory: chosenFolder, appFolder: appFolder)
        }
        #expect(exists(url))
        #expect(store.interruptedRecordings().count == 1)
    }

    @Test func recoversRecordingsAndDeletesEmptyOnes() throws {
        let start = Date(timeIntervalSince1970: 1_794_700_000)
        _ = try makeRecording(startDate: start)
        _ = try makeRecording(startDate: start.addingTimeInterval(60), frames: 0)
        let urls = store.interruptedRecordings()
        #expect(urls.count == 2)
        let result = SessionFileStore.recover(urls, prefix: "Session", directory: appFolder, appFolder: appFolder)
        #expect(result.saved.count == 1)
        #expect(result.failedCount == 0)
        #expect(store.interruptedRecordings().isEmpty)
    }

    @Test func sameStartTimeGetsAUniqueName() throws {
        let start = Date(timeIntervalSince1970: 1_794_700_000)
        let first = try SessionFileStore.save(makeRecording(startDate: start), startDate: start, prefix: "Session", directory: appFolder, appFolder: appFolder)
        let second = try SessionFileStore.save(makeRecording(startDate: start), startDate: start, prefix: "Session", directory: appFolder, appFolder: appFolder)
        #expect(second.name == first.name + " (2)")
    }
}
