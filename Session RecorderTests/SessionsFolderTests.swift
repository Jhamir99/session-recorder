import Foundation
import Testing
@testable import Session_Recorder

@MainActor
struct SessionsFolderTests {
    private let temporary: TemporaryFolder

    init() throws {
        temporary = try TemporaryFolder()
    }

    @Test func unavailableFolderFallsBackToTheAppFolder() {
        let app = URL(filePath: "/app"), chosen = URL(filePath: "/disk")
        #expect(SessionsFolderLogic.folderInUse(appFolder: app, chosen: nil, isChosenAvailable: false) == .app(app))
        #expect(SessionsFolderLogic.folderInUse(appFolder: app, chosen: chosen, isChosenAvailable: true).url == chosen)
        let fallback = SessionsFolderLogic.folderInUse(appFolder: app, chosen: chosen, isChosenAvailable: false)
        #expect(fallback == .fallback(app: app, unavailable: chosen))
        #expect(fallback.url == app)
    }

    @Test func appStorageDoesNotIncludeSimilarNames() {
        let container = URL(filePath: "/data/App")
        #expect(SessionsFolderLogic.isInsideAppStorage(URL(filePath: "/data/App/Documents"), appContainer: container))
        #expect(!SessionsFolderLogic.isInsideAppStorage(URL(filePath: "/data/App2/Documents"), appContainer: container))
    }

    @Test func movingSessionsNeverReplacesAnExistingOne() throws {
        let source = temporary.folder("Source"), destination = temporary.folder("Destination")
        for folder in [source, destination] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("new".utf8).write(to: source.appending(path: "Friday.caf"))
        try Data("other".utf8).write(to: source.appending(path: "Sunday.caf"))
        try Data("text".utf8).write(to: source.appending(path: "Notes.txt"))
        try Data("old".utf8).write(to: destination.appending(path: "Friday.caf"))

        let result = SessionsFolderService.moveSessions(from: source, to: destination) { _, _ in }

        #expect(result.moved == 2)
        #expect(result.failed == 0)
        #expect(try Data(contentsOf: destination.appending(path: "Friday.caf")) == Data("old".utf8))
        #expect(try Data(contentsOf: destination.appending(path: "Friday (2).caf")) == Data("new".utf8))
        #expect(fileExists(destination.appending(path: "Sunday.caf")))
        #expect(fileExists(source.appending(path: "Notes.txt")))
        #expect(SessionsFolderService.sessionFiles(in: source).isEmpty)
    }
}
