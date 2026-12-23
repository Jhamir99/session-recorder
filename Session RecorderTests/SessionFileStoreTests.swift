import Foundation
import Testing
@testable import Session_Recorder

/// Saving and recovering recordings in temporary folders (recording RF-6, RF-8; sessions-folder RF-5).
@MainActor
struct SessionFileStoreTests {
    private let temporary: TemporaryFolder
    private let store: SessionFileStore
    private let start = Date(timeIntervalSince1970: 1_794_700_000)
    private var appFolder: URL { temporary.folder("App") }
    private var chosenFolder: URL { temporary.folder("Chosen") }

    init() throws {
        temporary = try TemporaryFolder()
        store = SessionFileStore(sessionsDirectory: temporary.folder("App"), inProgressDirectory: temporary.folder("InProgress"))
    }

    private func makeRecording(startDate: Date? = nil, frames: Int = 4800) throws -> URL {
        let writer = try store.createRecording(startDate: startDate ?? start, quality: RecordingQuality(sampleRate: 48_000, bitDepth: 24), channelCount: 2)
        try TestAudio.write(frames: frames, to: writer)
        writer.close()
        return writer.url
    }

    private func save(_ url: URL) throws -> SessionFileStore.SavedRecording {
        try SessionFileStore.save(url, startDate: start, prefix: "Set", directory: chosenFolder, appFolder: appFolder)
    }

    /// A file where the folder should be makes it impossible to save there.
    private func blockFolder(_ url: URL) throws {
        try Data("x".utf8).write(to: temporary.url.appending(path: url.lastPathComponent))
    }

    @Test func savesInTheChosenFolderWithUniqueNames() throws {
        let url = try makeRecording()
        let first = try save(url)
        #expect(!first.usedAppFolderInstead)
        #expect(first.name.hasPrefix("Set "))
        #expect(!fileExists(url))
        #expect(try TestAudio.read(chosenFolder.appending(path: first.name + ".caf")) == TestAudio.expectedSamples(frames: 0..<4800))

        // Another recording with the same start time.
        let second = try save(makeRecording())
        #expect(second.name == first.name + " (2)")
    }

    @Test func fallsBackToTheAppFolder() throws {
        try blockFolder(chosenFolder)
        let saved = try save(makeRecording())
        #expect(saved.usedAppFolderInstead)
        #expect(fileExists(appFolder.appending(path: saved.name + ".caf")))
    }

    @Test func keepsTheRecordingWhenNoFolderWorks() throws {
        try blockFolder(chosenFolder)
        try blockFolder(appFolder)
        let url = try makeRecording()
        #expect(throws: (any Error).self) { try save(url) }
        #expect(store.interruptedRecordings().map(\.lastPathComponent) == [url.lastPathComponent])
    }

    @Test func recoversRecordingsAndDeletesEmptyOnes() throws {
        _ = try makeRecording()
        _ = try makeRecording(startDate: start.addingTimeInterval(60), frames: 0)
        let urls = store.interruptedRecordings()
        #expect(urls.count == 2)
        let result = SessionFileStore.recover(urls, prefix: "Session", directory: chosenFolder, appFolder: appFolder)
        #expect(result.saved.count == 1)
        #expect(result.failedCount == 0)
        #expect(store.interruptedRecordings().isEmpty)
        // The name keeps the time the recording started, not the time it was recovered.
        let name = try #require(result.saved.first?.name)
        #expect(SessionLibraryLogic.dateFromDefaultName(name, calendar: .current) == start)
    }
}
