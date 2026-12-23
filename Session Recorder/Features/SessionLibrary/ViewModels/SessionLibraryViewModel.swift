import Combine
import Foundation

/// Session list state (RF-1): sessions newest first, selection, and later rename/delete (RF-3, RF-4).
@MainActor
final class SessionLibraryViewModel: ObservableObject {
    @Published private(set) var sessions: [SessionItem] = []
    /// False until the first listing finished (avoids flashing the empty state).
    @Published private(set) var hasLoaded = false
    /// `12 sessions · 4.2 GB · 85 GB available` at the bottom of the list (settings RF-12).
    @Published private(set) var storageSummary: String?
    @Published var selectedSessionID: SessionItem.ID?
    /// Session whose rename sheet is open (RF-3).
    @Published var renamingSession: SessionItem?
    /// Session whose share sheet is open (RF-6).
    @Published var sharingSession: SessionItem?
    /// Detail shown in this window (set by the detail view); the Session menu controls its playback.
    @Published private(set) var activeDetail: SessionDetailViewModel?
    /// An export is running: on Mac the whole window is darkened behind the progress card.
    @Published var isExportInProgress = false
    /// Session waiting for delete confirmation (RF-4).
    @Published var deletingSession: SessionItem?
    /// Shown as an alert when a file operation fails.
    @Published var notice: LibraryNotice?

    /// Used when no sessions folder store is attached (previews, checks).
    private let defaultStore: SessionLibraryStore
    /// Sessions folder in use (sessions-folder RF-4); the list follows it.
    private(set) weak var foldersStore: SessionsFolderStore?

    /// Store for the folder in use now.
    private var store: SessionLibraryStore {
        guard let folder = foldersStore?.currentURL else { return defaultStore }
        return SessionLibraryStore(sessionsDirectory: folder)
    }
    /// Increases on every refresh so results of an older refresh are ignored.
    private var refreshGeneration = 0
    /// File to select once listed; kept across refreshes so a newer refresh (e.g. the Sessions tab
    /// appearing) does not drop it.
    private var pendingSelectionURL: URL?
    private var audioInfoTask: Task<Void, Never>?
    /// iCloud files the user opened; shown as downloading until they are on the device.
    private var requestedDownloads: Set<URL> = []
    private var cancellables: Set<AnyCancellable> = []
    private weak var recording: RecordingViewModel?
    /// App settings (export default; settings RF-10). Set by ContentView.
    weak var settingsStore: AppSettingsStore?
    private var activeDetailObservation: AnyCancellable?
    /// Stops the playback that currently owns the audio session (nil when nothing plays).
    private var stopActivePlayback: (@MainActor () -> Void)?

    /// Exports left by an earlier run are removed once per launch (RF-6).
    private static var hasRemovedLeftoverExports = false

    init(store: SessionLibraryStore = SessionLibraryStore()) {
        self.defaultStore = store
        if !Self.hasRemovedLeftoverExports {
            Self.hasRemovedLeftoverExports = true
            Task.detached(priority: .utility) { SessionExportService().removeAllExports() }
        }
    }

    /// Refreshes the list whenever a recording is saved or recovered (RF-1). Safe to call more than once.
    func attach(recording: RecordingViewModel) {
        guard self.recording !== recording else { return }
        self.recording = recording
        recording.sessionSaved
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    // MARK: Playback hand-off (RF-2)

    /// Playback stops recording meters and switches the audio session; ending restores both.
    var playbackHandoff: PlaybackHandoff {
        PlaybackHandoff(
            begin: { [weak self] stop in await self?.beginPlayback(stop: stop) },
            end: { [weak self] in await self?.endPlayback() }
        )
    }

    /// Stops any playback (Record tab selected, recording started).
    func stopPlayback() {
        stopActivePlayback?()
    }

    private func beginPlayback(stop: @escaping @MainActor () -> Void) async {
        let isFirst = stopActivePlayback == nil
        stopActivePlayback = stop
        // One playback for the whole app: the audio session is shared by every window.
        if let other = recording?.playbackOwner, other !== self { other.stopPlayback() }
        recording?.playbackOwner = self
        guard isFirst else { return }
        recording?.setPlaybackActive(true)
        await recording?.audioSource?.service.setPlaybackMode(true)
    }

    private func endPlayback() async {
        guard stopActivePlayback != nil else { return }
        stopActivePlayback = nil
        // Another window plays now and keeps the audio session.
        guard recording?.playbackOwner === self else { return }
        await recording?.audioSource?.service.setPlaybackMode(false)
        // Another playback may have started meanwhile; keep the meters stopped then.
        if stopActivePlayback == nil, recording?.playbackOwner === self {
            recording?.playbackOwner = nil
            recording?.setPlaybackActive(false)
        }
    }

    // MARK: Rename (RF-3)

    func startRename(_ session: SessionItem) {
        renamingSession = session
    }

    /// Live validation for the rename sheet: trimmed name, or why it cannot be used.
    func validateRename(_ text: String, for session: SessionItem) -> Result<String, RenameError> {
        SessionLibraryLogic.validateRename(text, currentName: session.name, existingNames: Set(sessions.map(\.name)))
    }

    /// Renames the file; the row and the selection follow the new name. False if it was not renamed.
    @discardableResult
    func rename(_ session: SessionItem, to text: String) -> Bool {
        guard case .success(let name) = validateRename(text, for: session) else { return false }
        do {
            let newURL = try store.rename(session.url, to: name)
            if let index = sessions.firstIndex(where: { $0.id == session.id }) {
                sessions[index].url = newURL
                sessions[index].name = name
            }
            // The ID (file identifier) is kept, so the selection and an open detail stay as they are.
            renamingSession = nil
            refresh()
            return true
        } catch {
            notice = LibraryNotice(kind: .operationFailed(message: String(localized: "The session could not be renamed. Please try again.", comment: "Rename error")))
            refresh()
            return false
        }
    }

    // MARK: Trim (RF-5)

    /// Unique names come from the current list; the saved session is listed and opened.
    var trimContext: TrimContext {
        TrimContext(
            existingNames: { [weak self] in Set(self?.sessions.map(\.name) ?? []) },
            sessionsDirectory: { [weak self] in self?.store.sessionsDirectory ?? SessionFileStore.defaultSessionsDirectory },
            didSave: { [weak self] url in self?.refresh(selecting: url) }
        )
    }

    // MARK: iCloud downloads (sessions-folder RF-4)

    /// Downloads a session that is only in iCloud Drive (its detail was opened).
    func requestDownload(_ session: SessionItem) {
        guard session.audio == .notDownloaded, !isPreview else { return }
        let url = session.url
        requestedDownloads.insert(url)
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index].audio = .downloading
        }
        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) { try SessionLibraryStore.startDownload(of: url) }.value
            } catch {
                self?.requestedDownloads.remove(url)
                self?.notice = LibraryNotice(kind: .operationFailed(message: String(localized: "The session could not be downloaded. Check your connection and try again.", comment: "iCloud download error")))
            }
            self?.refresh()
        }
    }

    // MARK: Share (RF-6)

    func startShare(_ session: SessionItem) {
        sharingSession = session
    }

    // MARK: Order (settings RF-11)

    /// Saved in Settings storage (`library_sort_order_v1`); changing it re-sorts the list at once.
    var sortOrder: SessionSortOrder {
        get { settingsStore?.sortOrder ?? .newestFirst }
        set {
            settingsStore?.sortOrder = newValue
            sessions = SettingsLogic.sorted(sessions, by: newValue)
        }
    }

    /// Format the share sheet opens with: the fixed default from Settings, or nil for the last used one.
    var initialExportChoice: ExportChoice? {
        if case .fixed(let choice) = settingsStore?.settings.exportDefault { return choice }
        return nil
    }

    // MARK: Delete (RF-4)

    /// Asks for confirmation first (the dialog names the session).
    func requestDelete(_ session: SessionItem) {
        deletingSession = session
    }

    func delete(_ session: SessionItem) {
        deletingSession = nil
        // Stop playback before the file goes away (it may be the playing session).
        if selectedSessionID == session.id {
            stopPlayback()
        }
        do {
            try store.delete(session.url)
            sessions.removeAll { $0.id == session.id }
            if selectedSessionID == session.id {
                selectedSessionID = nil
            }
        } catch {
            notice = LibraryNotice(kind: .operationFailed(message: String(localized: "The session could not be deleted. Please try again.", comment: "Delete error")))
        }
        refresh()
    }

    // MARK: Saved notice on the Record tab

    /// A recording saves into the folder in use, the same one the library lists.
    private func sessionURL(named name: String) -> URL {
        store.sessionsDirectory.appending(path: name).appendingPathExtension(SessionFileStore.fileExtension)
    }

    /// Lists the folder and selects the session, which opens its detail (View on the saved notice).
    func showSession(named name: String) {
        refresh(selecting: sessionURL(named: name))
    }

    /// Deletes a just-saved session (Remove on the saved notice, after confirmation). False if it failed.
    @discardableResult
    func deleteSession(named name: String) -> Bool {
        let url = sessionURL(named: name)
        if let session = sessions.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            delete(session)
            return notice == nil
        }
        // Not listed yet (the refresh after saving may still be running).
        do {
            try store.delete(url)
            refresh()
            return true
        } catch {
            notice = LibraryNotice(kind: .operationFailed(message: String(localized: "The session could not be deleted. Please try again.", comment: "Delete error")))
            return false
        }
    }

    func detailDidAppear(_ detail: SessionDetailViewModel) {
        activeDetail = detail
        // Menus observe the library: forward detail changes (player ready, playing) so they update.
        activeDetailObservation = detail.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    func detailDidDisappear(_ detail: SessionDetailViewModel) {
        guard activeDetail === detail else { return }
        activeDetail = nil
        activeDetailObservation = nil
    }

    /// Playback shortcuts (Space, ⌘← / ⌘→) are possible: a detail is open, no recording, no dialog (RF-8).
    func canControlPlayback(isRecordingActive: Bool) -> Bool {
        guard let activeDetail, !hasOpenDialog, !isRecordingActive else { return false }
        return activeDetail.canPlay
    }

    /// Lists the sessions folder in use; switching folders refreshes the list (sessions-folder RF-4).
    func attach(folders: SessionsFolderStore) {
        guard foldersStore !== folders else { return }
        foldersStore = folders
        folders.$folder
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.selectedSessionID = nil
                self?.requestedDownloads = []
                self?.refresh()
            }
            .store(in: &cancellables)
        folders.$contentsVersion
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    /// The folder, or its parent while it does not exist yet (free space is read from its volume).
    nonisolated private static func existingFolder(for url: URL) -> URL {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : url.deletingLastPathComponent()
    }

    /// Delete confirmation (session-library RF-4, sessions-folder RF-4).
    var deleteConfirmation: (button: String, message: String) {
        #if os(macOS)
        return (String(localized: "Move to Trash", comment: "Delete confirmation"),
                String(localized: "The session will be moved to the Trash.", comment: "Delete confirmation"))
        #else
        if foldersStore?.isAppFolder ?? true {
            return (String(localized: "Delete", comment: "Delete confirmation"),
                    String(localized: "This session will be deleted from this device. This can't be undone.", comment: "Delete confirmation"))
        }
        return (String(localized: "Delete", comment: "Delete confirmation"),
                String(localized: "This session will be deleted from the sessions folder. If the folder supports it, you can restore it from Recently Deleted in the Files app.", comment: "Delete confirmation, chosen folder"))
        #endif
    }

    /// A sheet or dialog is open (rename, share, delete): keyboard shortcuts must not act behind it (RF-8).
    var hasOpenDialog: Bool {
        renamingSession != nil || sharingSession != nil || deletingSession != nil
    }

    var selectedSession: SessionItem? {
        sessions.first { $0.id == selectedSessionID }
    }

    /// Lists the folder off the main thread, then reads durations/formats (NFR-2).
    /// Audio info already known for an unchanged file is kept, so rows do not flicker.
    /// `selecting`: a file to select once listed (e.g. a new trimmed session).
    /// Previews: sessions are set directly and the folder is never read.
    var isPreview = false

    /// Previews only (see +Preview): shows sessions and dialogs without reading files.
    func applyPreview(sessions: [SessionItem], selectedID: SessionItem.ID? = nil,
                      renaming: SessionItem? = nil, deleting: SessionItem? = nil) {
        isPreview = true
        self.sessions = sessions
        hasLoaded = true
        selectedSessionID = selectedID
        renamingSession = renaming
        deletingSession = deleting
    }

    func refresh(selecting urlToSelect: URL? = nil) {
        guard !isPreview else { return }
        if let urlToSelect { pendingSelectionURL = urlToSelect }
        refreshGeneration += 1
        let generation = refreshGeneration
        let store = store
        let known = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        audioInfoTask?.cancel()
        audioInfoTask = Task { [weak self] in
            let (listed, freeBytes) = await Task.detached(priority: .userInitiated) {
                (store.listSessions(), SessionLibraryStore.freeBytes(at: Self.existingFolder(for: store.sessionsDirectory)))
            }.value
            guard let self, generation == refreshGeneration else { return }
            storageSummary = SettingsLogic.storageSummary(
                sessionCount: listed.count,
                totalBytes: listed.reduce(0) { $0 + $1.fileSizeBytes },
                freeBytes: freeBytes
            )
            requestedDownloads.formIntersection(listed.filter(\.isNotOnDevice).map(\.url))
            let requestedDownloads = requestedDownloads
            sessions = SettingsLogic.sorted(listed, by: sortOrder).map { item in
                if item.audio == .notDownloaded, requestedDownloads.contains(item.url) {
                    // Requested, but iCloud has not started it yet.
                    var requested = item
                    requested.audio = .downloading
                    return requested
                }
                guard item.audio == .loading, let previous = known[item.id], previous.fileSizeBytes == item.fileSizeBytes,
                      previous.audio != .loading, !previous.isNotOnDevice else { return item }
                var kept = item
                kept.audio = previous.audio
                return kept
            }
            hasLoaded = true
            if let urlToSelect = pendingSelectionURL,
               let item = sessions.first(where: { $0.url.standardizedFileURL == urlToSelect.standardizedFileURL }) {
                pendingSelectionURL = nil
                selectedSessionID = item.id
            } else if let selectedSessionID, !sessions.contains(where: { $0.id == selectedSessionID }) {
                self.selectedSessionID = nil
            }
            await loadAudioInfo(generation: generation)
            // iCloud downloads in progress: list again shortly until they are on the device.
            if sessions.contains(where: \.isDownloading) {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled, generation == refreshGeneration { refresh() }
            }
        }
    }

    /// Reads headers in the background in batches and applies each batch at once, so the list is not
    /// recomputed once per session.
    private func loadAudioInfo(generation: Int) async {
        let pending = sessions.filter { $0.audio == .loading }.map(\.url)
        let batchSize = 25
        for start in stride(from: 0, to: pending.count, by: batchSize) {
            guard !Task.isCancelled else { return }
            let batch = Array(pending[start..<min(start + batchSize, pending.count)])
            let states = await Task.detached(priority: .utility) {
                batch.map { ($0, SessionLibraryStore.readAudioState(at: $0)) }
            }.value
            guard generation == refreshGeneration else { return }
            var updated = sessions
            for (url, state) in states {
                if let index = updated.firstIndex(where: { $0.url == url }) {
                    updated[index].audio = state
                }
            }
            sessions = updated
        }
    }
}
