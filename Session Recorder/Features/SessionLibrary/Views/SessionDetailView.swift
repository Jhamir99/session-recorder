import SwiftUI

/// Session detail (RF-2): date, duration, format, size, waveform and player. Actions come later.
struct SessionDetailView: View {
    @StateObject private var viewModel: SessionDetailViewModel
    /// Latest list item (e.g. after a rename); the view model keeps its own state for the same file.
    private let session: SessionItem?
    /// A recording exists: playback is disabled (RF-2).
    let isRecordingActive: Bool
    var onRename: (() -> Void)?
    var onShare: (() -> Void)?
    var onDelete: (() -> Void)?
    #if os(iOS)
    /// Show in Files: the system file browser at the session's folder (sessions-folder RF-6).
    @State private var isShowingInFiles = false
    #endif

    /// Told when this detail appears/disappears, so the Session menu controls the right playback.
    private weak var library: SessionLibraryViewModel?

    init(
        library: SessionLibraryViewModel? = nil,
        session: SessionItem,
        handoff: PlaybackHandoff,
        isRecordingActive: Bool,
        trimContext: TrimContext? = nil,
        onRename: (() -> Void)? = nil,
        onShare: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(wrappedValue: SessionDetailViewModel(session: session, handoff: handoff, trimContext: trimContext))
        self.library = library
        self.session = session
        self.isRecordingActive = isRecordingActive
        self.onRename = onRename
        self.onShare = onShare
        self.onDelete = onDelete
    }

    init(viewModel: SessionDetailViewModel, isRecordingActive: Bool = false) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.session = nil
        self.isRecordingActive = isRecordingActive
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                infoSection
                waveformSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(viewModel.isTrimming ? String(localized: "Trim", comment: "Title while trimming a session") : viewModel.session.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // While trimming, Cancel replaces Back; hiding Back also turns off the swipe-back gesture, which
        // the handles would otherwise trigger when dragged.
        .navigationBarBackButtonHidden(viewModel.isTrimming)
        .task {
            viewModel.setPlaybackBlocked(isRecordingActive)
            requestDownload()
            viewModel.load()
        }
        .onChange(of: session) { _, updated in
            if let updated { viewModel.sessionDidChange(updated) }
        }
        .onChange(of: isRecordingActive) { _, active in
            viewModel.setPlaybackBlocked(active)
        }
        .onAppear { library?.detailDidAppear(viewModel) }
        .onDisappear {
            viewModel.cancel()
            library?.detailDidDisappear(viewModel)
        }
        .toolbar {
            if viewModel.isTrimming {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { viewModel.cancelTrim() }
                        .disabled(viewModel.isSavingTrim)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSavingTrim {
                        ProgressView()
                    } else {
                        // Prominent (filled) like the main action in system apps; Cancel stays plain.
                        Button("Save") { viewModel.saveTrim() }
                            .buttonStyle(.glassProminent)
                            .disabled(!viewModel.canSaveTrim)
                    }
                }
            } else {
                // Quick Share next to the actions menu.
                if let onShare {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Share…", systemImage: "square.and.arrow.up", action: onShare)
                            .disabled(viewModel.session.isUnreadable || viewModel.session.isNotOnDevice)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    actionsMenu
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $isShowingInFiles) {
            FolderBrowserView(directoryURL: viewModel.session.url.deletingLastPathComponent())
                .ignoresSafeArea()
        }
        #endif
        .alert(
            viewModel.trimErrorMessage ?? "",
            isPresented: Binding(
                get: { viewModel.trimErrorMessage != nil },
                set: { if !$0 { viewModel.trimErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Opening a session that is only in iCloud Drive downloads it (sessions-folder RF-4).
    private func requestDownload() {
        if let session { library?.requestDownload(session) }
    }

    /// Session actions (more are added with delete, trim and share).
    private var actionsMenu: some View {
        Menu("Actions", systemImage: "ellipsis.circle") {
            menuItems
                // Mac menus hide item icons unless asked to show them.
                .labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Group {
            Button("Trim…", systemImage: "scissors") {
                viewModel.startTrim()
            }
            .disabled(viewModel.audioInfo == nil || viewModel.isTrimming)
            if let onShare {
                Button("Share…", systemImage: "square.and.arrow.up", action: onShare)
                    .disabled(viewModel.session.isUnreadable || viewModel.session.isNotOnDevice)
            }
            if let onRename {
                Button("Rename…", systemImage: "pencil", action: onRename)
            }
            #if os(macOS)
            Button("Show in Finder", systemImage: "folder") {
                SessionLibraryStore.revealInFinder(viewModel.session.url)
            }
            #else
            Button("Show in Files", systemImage: "folder") {
                isShowingInFiles = true
            }
            #endif
            if let onDelete {
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive, action: onDelete)
            }
        }
    }

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(viewModel.session.name)
                .font(.title2.weight(.semibold))
            Text(viewModel.session.recordedDate, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute().second())
                .foregroundStyle(.secondary)
            Text(detailsLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    /// `1:00:11 · Stereo · 24-bit/48 kHz · 1.04 GB`.
    private var detailsLine: String {
        let size = RecordingLogic.formatFileSize(viewModel.session.fileSizeBytes)
        switch viewModel.session.audio {
        case .loading:
            return size
        case .readable(let info):
            return [SessionLibraryLogic.formatPlaybackTime(info.duration), info.format.label, size].joined(separator: " · ")
        case .unreadable, .notDownloaded, .downloading:
            return size
        }
    }

    /// Seeking is possible once the player opened the file.
    private var seekAction: ((TimeInterval) -> Void)? {
        guard viewModel.canPlay else { return nil }
        let viewModel = viewModel
        return { viewModel.seek(to: $0) }
    }

    @ViewBuilder
    private var waveformSection: some View {
        if viewModel.session.audio == .notDownloaded {
            ContentUnavailableView {
                Label("In iCloud Drive", systemImage: "icloud.and.arrow.down")
            } actions: {
                Button("Download", action: requestDownload)
            }
        } else if viewModel.session.isDownloading {
            ContentUnavailableView {
                Label("Downloading…", systemImage: "icloud.and.arrow.down")
            } description: {
                Text("This session is in iCloud Drive and is being downloaded to this device.")
            } actions: {
                ProgressView()
            }
        } else if viewModel.session.isUnreadable {
            ContentUnavailableView(
                "Can't be played",
                systemImage: "exclamationmark.triangle",
                description: Text("This file is damaged or is not a supported audio file.")
            )
        } else {
            WaveformView(
                waveform: viewModel.waveform,
                duration: viewModel.duration,
                isLoading: !viewModel.isWaveformComplete,
                progress: viewModel.progress,
                onSeek: viewModel.isTrimming ? nil : seekAction,
                trimRange: viewModel.trimRange,
                onTrim: { viewModel.setTrimTime($1, for: $0) },
                isMuted: viewModel.trimEdge != nil
            )
            .frame(maxWidth: .infinity)
            // Smaller while a part is shown enlarged below.
            .frame(height: viewModel.trimEdge == nil ? 80 : 44)

            if let trimRange = viewModel.trimRange {
                TrimControlsView(
                    range: trimRange,
                    selectedEdge: viewModel.trimEdge,
                    canPlay: viewModel.canPlay,
                    isPlaying: viewModel.isPlaying,
                    onSelectEdge: { viewModel.selectTrimEdge($0) },
                    onPlaySelection: { viewModel.isPlaying ? viewModel.pause() : viewModel.playSelection() }
                ) {
                    if let edge = viewModel.trimEdge {
                        TrimZoomView(
                            waveform: viewModel.waveform,
                            window: viewModel.trimZoomWindow,
                            range: trimRange,
                            edge: edge,
                            progress: viewModel.progress,
                            onDrag: { viewModel.setTrimTime($0, for: edge, keepsZoom: true) },
                            onDragEnd: { viewModel.centerTrimZoom() },
                            onNudge: { viewModel.nudgeTrimEdge(by: $0) },
                            onClose: { viewModel.selectTrimEdge(nil) }
                        )
                        // Start and end are different controls: a drag never continues on the other one.
                        .id(edge)
                    }
                }
            } else {
                playerControls
            }
            if viewModel.isPlaybackBlocked {
                Label("Playback is unavailable while recording.", systemImage: "record.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var playerControls: some View {
        PlayerControlsView(
            progress: viewModel.progress,
            duration: viewModel.duration,
            isPlaying: viewModel.isPlaying,
            isEnabled: viewModel.canPlay,
            onTogglePlayback: { viewModel.togglePlayback() },
            onSkip: { viewModel.skip(by: $0) }
        )
    }
}
