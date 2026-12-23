import SwiftUI

struct ContentView: View {
    private enum AppTab: Hashable {
        case record
        case sessions
    }

    @State private var selectedTab: AppTab = .record
    @State private var isShowingSourceSheet = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var windowID = UUID()
    @StateObject private var audioSourceViewModel: AudioSourceSelectionViewModel
    @StateObject private var recordingViewModel: RecordingViewModel
    /// Owned but not observed here (`@State`, not `@StateObject`): only the Sessions tab observes it, so list
    /// updates do not rebuild the whole window.
    @State private var libraryViewModel: SessionLibraryViewModel
    @StateObject private var firstUseViewModel = FirstUseViewModel()
    @StateObject private var settingsStore: AppSettingsStore
    @StateObject private var foldersStore: SessionsFolderStore
    @State private var isShowingSettings = false
    /// Session waiting for confirmation to be removed from the saved notice.
    @State private var removingSessionName: String?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isShowingLiveActivityOffer = false
    #endif

    init(
        audioSourceViewModel: AudioSourceSelectionViewModel? = nil,
        recordingViewModel: RecordingViewModel? = nil,
        libraryViewModel: SessionLibraryViewModel? = nil,
        settingsStore: AppSettingsStore? = nil,
        foldersStore: SessionsFolderStore? = nil
    ) {
        _foldersStore = StateObject(wrappedValue: foldersStore ?? SessionsFolderStore())
        _settingsStore = StateObject(wrappedValue: settingsStore ?? AppSettingsStore())
        _audioSourceViewModel = StateObject(wrappedValue: audioSourceViewModel ?? AudioSourceSelectionViewModel())
        _recordingViewModel = StateObject(wrappedValue: recordingViewModel ?? RecordingViewModel())
        _libraryViewModel = State(initialValue: libraryViewModel ?? SessionLibraryViewModel())
    }

    var body: some View {
        // Bottom tab bar on iPhone; sidebar-adaptable on iPad and Mac.
        TabView(selection: $selectedTab) {
            Tab("Record", systemImage: "record.circle", value: AppTab.record) {
                recordTab
            }
            Tab("Sessions", systemImage: "list.bullet", value: AppTab.sessions) {
                sessionsTab
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Theme for all windows (settings RF-13); also re-applied when a new window/scene appears.
        .onChange(of: settingsStore.settings.theme, initial: true) { _, theme in
            ThemeApplier.apply(theme)
        }
        // Settings at the bottom left of the sidebar (Mac, iPad sidebar).
        .tabViewSidebarBottomBar {
            HStack {
                sidebarSettingsButton
                Spacer()
            }
            // Same inset as the tab items, clear of the rounded screen corner on iPad.
            #if os(iOS)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            #else
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            #endif
        }
        .environmentObject(settingsStore)
        .environmentObject(foldersStore)
        .environment(\.waveformStyle, settingsStore.settings.waveformStyle)
        // iPhone/iPad settings sheet (Mac uses the Settings window, ⌘,).
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(showsDoneButton: true)
                .environmentObject(settingsStore)
                .environmentObject(foldersStore)
        }
        .sheet(isPresented: showsExplanationSheet) { explanation }
        #if os(iOS)
        .fullScreenCover(isPresented: showsExplanationFullScreen) { explanation }
        // Asked once (live-activity RF-8).
        .alert("Show Recordings on the Lock Screen?", isPresented: $isShowingLiveActivityOffer) {
            Button("Not Now", role: .cancel) { settingsStore.settings.liveActivity = false }
            Button("Turn On") { settingsStore.settings.liveActivity = true }
        } message: {
            Text("See that you are still recording, for how long, and whether it clipped, without unlocking. You can change this later in Settings.")
        }
        // After the audio-input prompt was answered (live-activity RF-8).
        .onChange(of: audioSourceViewModel.permissionState) { offerLiveActivityIfNeeded() }
        // Answered in another window.
        .onChange(of: settingsStore.settings.liveActivity) { isShowingLiveActivityOffer = false }
        #endif
        #if os(macOS)
        .overlay { ExportDimmingOverlay(library: libraryViewModel) }
        .background(SpaceKeyHandler(onSpace: handleSpaceKey))
        #endif
        // Injected at the root so tabs and sheets presented from them share the same state.
        .environmentObject(audioSourceViewModel)
        .task {
            recordingViewModel.attach(settings: settingsStore)
            recordingViewModel.attach(folders: foldersStore)
            libraryViewModel.attach(folders: foldersStore)
            libraryViewModel.settingsStore = settingsStore
            libraryViewModel.attach(recording: recordingViewModel)
            firstUseViewModel.attach(audioSource: audioSourceViewModel)
            recordingViewModel.attach(audioSource: audioSourceViewModel)
            #if os(iOS)
            offerLiveActivityIfNeeded()
            #endif
        }
        // Recording starts from the Record tab in the recording audio configuration: stop library playback.
        .onChange(of: selectedTab) { _, tab in
            if tab == .record {
                libraryViewModel.stopPlayback()
                // Playback in another window also blocks recording.
                recordingViewModel.playbackOwner?.stopPlayback()
            }
        }
        // Idle meters stop in the background and on the Sessions tab; a recording keeps going (RF-7).
        .onChange(of: selectedTab == .record && scenePhase != .background, initial: true) { _, visible in
            recordingViewModel.setMetersVisible(visible, inWindow: windowID)
        }
        .onAppear {
            recordingViewModel.setMetersVisible(selectedTab == .record && scenePhase != .background, inWindow: windowID)
        }
        .onDisappear { recordingViewModel.setMetersVisible(false, inWindow: windowID) }
        // Recording menu and shortcuts act on this window's recording (RF-9).
        .focusedSceneObject(recordingViewModel)
        .focusedSceneObject(libraryViewModel)
        .focusedSceneValue(\.chooseRecordingSource, ChooseRecordingSourceAction(windowID: windowID) {
            selectedTab = .record
            isShowingSourceSheet = true
        })
        .onChange(of: scenePhase) { _, phase in
            // Sessions may have been renamed or deleted in Files/Finder meanwhile (RF-1).
            if phase == .active {
                recordingViewModel.appDidBecomeActive()
                // A drive may have been plugged in or removed meanwhile (sessions-folder RF-5).
                foldersStore.refreshAvailability()
                libraryViewModel.refresh()
            }
        }
        // Tapping the Live Activity (live-activity RF-6).
        .onOpenURL { url in
            if url.host() == "record" { selectedTab = .record }
        }
        #if os(macOS)
        // On Mac the scene stays active while another app (e.g. Finder) is in front, so refresh when the
        // app itself becomes active again (RF-1).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            foldersStore.refreshAvailability()
            libraryViewModel.refresh()
        }
        #endif
    }

    #if os(macOS)
    /// Same rules as the Space menu item: recording first, otherwise the open session; never behind a dialog.
    private func handleSpaceKey() -> Bool {
        guard !libraryViewModel.hasOpenDialog, !isShowingSourceSheet else { return false }
        // Nothing to pause yet; used anyway, so Space does not press a focused button.
        if case .countdown = recordingViewModel.state { return true }
        if recordingViewModel.state.hasActiveRecording {
            guard recordingViewModel.state == .recording || recordingViewModel.canResume else { return false }
            recordingViewModel.togglePauseFromKeyboard()
            return true
        }
        guard libraryViewModel.canControlPlayback(isRecordingActive: false),
              let detail = libraryViewModel.activeDetail else { return false }
        detail.togglePlaybackFromKeyboard()
        return true
    }
    #endif

    /// Gear + "Settings" at the bottom of the sidebar, aligned with the tab items (Mac, iPad).
    @ViewBuilder
    private var sidebarSettingsButton: some View {
        #if os(macOS)
        SettingsLink {
            Label("Settings", systemImage: "gearshape")
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.borderless)
        #else
        Button {
            isShowingSettings = true
        } label: {
            Label("Settings", systemImage: "gearshape")
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.borderless)
        #endif
    }

    private var settingsButton: some View {
        Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
    }

    private var audioAccess: AudioAccessState {
        AudioAccessLogic.accessState(for: audioSourceViewModel.permissionState)
    }

    #if os(iOS)
    private func offerLiveActivityIfNeeded() {
        guard RecordingActivityLogic.showsOffer(
            access: firstUseViewModel.access(for: audioSourceViewModel.permissionState),
            choice: settingsStore.settings.liveActivity,
            isAllowedBySystem: RecordingActivityService.isAllowedBySystem,
            hasActiveRecording: recordingViewModel.state.hasActiveRecording
        ) else { return }
        isShowingLiveActivityOffer = true
    }
    #endif

    /// First-use explanation (RF-1): full screen on iPhone, a sheet on iPad and Mac.
    private var explanation: some View {
        FirstUseExplanationView(
            onContinue: firstUseViewModel.continueFromExplanation,
            onNotNow: firstUseViewModel.dismissExplanation
        )
    }

    private var showsExplanationFullScreen: Binding<Bool> {
        #if os(iOS)
        Binding(
            get: { firstUseViewModel.isShowingExplanation && horizontalSizeClass == .compact },
            set: { if !$0 { firstUseViewModel.isShowingExplanation = false } }
        )
        #else
        .constant(false)
        #endif
    }

    private var showsExplanationSheet: Binding<Bool> {
        Binding(
            get: {
                #if os(iOS)
                firstUseViewModel.isShowingExplanation && horizontalSizeClass != .compact
                #else
                firstUseViewModel.isShowingExplanation
                #endif
            },
            set: { if !$0 { firstUseViewModel.isShowingExplanation = false } }
        )
    }

    private var recordTab: some View {
        NavigationStack {
            recordLayout
                .navigationTitle("Record")
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { settingsButton }
                }
                #endif
        }
        .sheet(isPresented: $isShowingSourceSheet) {
            sourceSheet
        }
        .alert(
            "Delete “\(removingSessionName ?? "")”?",
            isPresented: removeSessionAlertBinding,
            presenting: removingSessionName
        ) { name in
            Button(libraryViewModel.deleteConfirmation.button, role: .destructive) {
                if libraryViewModel.deleteSession(named: name) {
                    recordingViewModel.dismissNotice()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(libraryViewModel.deleteConfirmation.message)
        }
    }

    /// The controls stay visible at the bottom; the rest scrolls when it does not fit (large text, several
    /// notices). iPhone in landscape: two columns, with the time and the controls on the right.
    @ViewBuilder
    private var recordLayout: some View {
        if isShortScreen {
            HStack(spacing: 0) {
                recordScroll {
                    recordSource
                    recordNotices
                }
                VStack(spacing: 0) {
                    recordScroll { recordStatus }
                    recordControls
                }
            }
        } else {
            VStack(spacing: 0) {
                recordScroll {
                    recordSource
                    recordStatus
                    recordNotices
                }
                recordControls
            }
        }
    }

    private var isShortScreen: Bool {
        #if os(iOS)
        verticalSizeClass == .compact
        #else
        false
        #endif
    }

    private func recordScroll<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .id(Self.scrollContentID)
            }
            .scrollBounceBehavior(.basedOnSize)
            // In landscape the other styles draw a band behind only half of the title.
            .scrollEdgeEffectStyle(.soft, for: .top)
            // A new notice must be seen even when it does not fit (does nothing when everything fits).
            .onChange(of: recordingViewModel.notice?.id) { _, id in
                if id != nil { showNotices(proxy) }
            }
            .onChange(of: audioSourceViewModel.recordTabMessage?.id) { _, id in
                if id != nil { showNotices(proxy) }
            }
        }
    }

    private static let scrollContentID = "scrollContent"

    private func showNotices(_ proxy: ScrollViewProxy) {
        // After the notice is laid out. Notices are last, so the bottom of the content shows them with its margin.
        Task { withAnimation { proxy.scrollTo(Self.scrollContentID, anchor: .bottom) } }
    }

    private var hasNotice: Bool {
        recordingViewModel.notice != nil || audioSourceViewModel.recordTabMessage != nil
    }

    /// Source row and level meters (or why audio input is not available).
    @ViewBuilder
    private var recordSource: some View {
        AudioSourceSummaryRow(
            qualityLabel: recordingViewModel.quality?.label,
            isLocked: recordingViewModel.state.hasActiveRecording
        ) { isShowingSourceSheet = true }

        // USB-C note: built-in microphone and no external device (first-use RF-6). In landscape a notice takes
        // its place.
        if !(isShortScreen && hasNotice), AudioAccessLogic.showsExternalDeviceNote(
            access: audioAccess,
            selectedDevice: audioSourceViewModel.selectedDevice,
            devices: audioSourceViewModel.rawDevices,
            hasActiveRecording: recordingViewModel.state.hasActiveRecording
        ) {
            Label("For the best quality, connect your mixer or audio interface over USB-C.", systemImage: "cable.connector")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        if audioAccess != .allowed {
            // In place of the meters while audio input is not allowed (first-use RF-3).
            AudioAccessNoticeView(
                access: audioAccess,
                onAllow: firstUseViewModel.requestAccess,
                onOpenSettings: firstUseViewModel.openSettings
            )
            .padding(.top, 8)
        } else if recordingViewModel.meteredChannelCount > 0 {
            LiveLevelMetersView(
                meters: recordingViewModel.meters,
                style: settingsStore.settings.meterStyle,
                onTap: recordingViewModel.resetHeldPeaks
            )
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var recordStatus: some View {
        if recordingViewModel.state.hasActiveRecording {
            RecordingStatusView(state: recordingViewModel.state, liveInfo: recordingViewModel.liveInfo)
                .padding(.top, isShortScreen ? 0 : 16)
        }
    }

    @ViewBuilder
    private var recordNotices: some View {
        // Source changed by itself (device connected or disconnected), with the other notices.
        if let message = audioSourceViewModel.recordTabMessage {
            let severity: RecordingNotice.Severity = message.kind == .deviceDisconnected ? .warning : .success
            noticeBox(severity) {
                noticeRow(message.text, severity: severity, onDismiss: audioSourceViewModel.dismissRecordTabMessage)
            }
        }

        if let notice = recordingViewModel.notice {
            if let sessionName = notice.sessionName, isListed(notice) {
                savedNoticeView(notice, sessionName: sessionName)
            } else {
                noticeBox(notice.severity) { recordingNoticeView(notice) }
            }
        }

        if recordingViewModel.showsDoNotDisturbTip {
            doNotDisturbTip
        }
    }

    private var recordControls: some View {
        RecordingControlsView(
            state: recordingViewModel.state,
            canRecord: recordingViewModel.canRecord,
            canResume: recordingViewModel.canResume,
            onRecord: recordingViewModel.startRecording,
            onCancelCountdown: recordingViewModel.cancelCountdown,
            onPause: recordingViewModel.pauseRecording,
            onResume: recordingViewModel.resumeRecording,
            onStop: recordingViewModel.stopRecording
        )
        .padding([.horizontal, .bottom])
    }

    /// False when the session went to the App Folder while the library lists the chosen folder (e.g. it is
    /// full): View and Remove would not find it.
    private func isListed(_ notice: RecordingNotice) -> Bool {
        if case .savedInAppFolder = notice.kind { return foldersStore.isAppFolder }
        return true
    }

    /// Notice text with an icon colored by severity, and a button to dismiss it.
    private func recordingNoticeView(_ notice: RecordingNotice) -> some View {
        noticeRow(notice.text, severity: notice.severity, onDismiss: recordingViewModel.dismissNotice)
    }

    private func noticeRow(_ text: String, severity: RecordingNotice.Severity, onDismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: noticeIcon(severity))
                .foregroundStyle(noticeColor(severity))
            Text(text)
                .font(.footnote)
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark.circle.fill", action: onDismiss)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
        }
    }

    /// A session was saved: the notice in a box, with buttons to open it in Sessions or remove it
    /// (after confirmation).
    private func savedNoticeView(_ notice: RecordingNotice, sessionName: String) -> some View {
        noticeBox(notice.severity) {
            VStack(alignment: .leading, spacing: 10) {
                recordingNoticeView(notice)
                HStack(spacing: 8) {
                    Button("View") { showSavedSession(named: sessionName) }
                        #if os(macOS)
                        // Bordered buttons on Mac ignore the tint and the destructive role; match iPhone.
                        .foregroundStyle(.tint)
                        #endif
                    Button("Remove", role: .destructive) { removingSessionName = sessionName }
                        #if os(macOS)
                        .foregroundStyle(.red)
                        #endif
                }
                .font(.footnote)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    /// Box shared by the Record tab notices, tinted by severity (same look as the sessions folder banner).
    private func noticeBox<Content: View>(_ severity: RecordingNotice.Severity, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(noticeBackground(severity), in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 8)
    }

    /// Success uses the neutral background of the Do Not Disturb tip: green clashed with the blue and red
    /// buttons; the green icon is enough.
    private func noticeBackground(_ severity: RecordingNotice.Severity) -> AnyShapeStyle {
        switch severity {
        case .error, .warning: AnyShapeStyle(noticeColor(severity).opacity(0.12))
        case .success, .progress: AnyShapeStyle(.quaternary.opacity(0.5))
        }
    }

    private func noticeIcon(_ severity: RecordingNotice.Severity) -> String {
        switch severity {
        case .error: "exclamationmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        case .progress: "arrow.down.circle"
        }
    }

    private func noticeColor(_ severity: RecordingNotice.Severity) -> Color {
        switch severity {
        case .error: .red
        case .warning: .orange
        case .success: .green
        case .progress: .secondary
        }
    }

    private func showSavedSession(named name: String) {
        recordingViewModel.dismissNotice()
        libraryViewModel.showSession(named: name)
        selectedTab = .sessions
    }

    /// Centered confirmation before removing the session from the saved notice.
    private var removeSessionAlertBinding: Binding<Bool> {
        Binding(
            get: { removingSessionName != nil },
            set: { if !$0 { removingSessionName = nil } }
        )
    }

    // iPhone/iPad only (the view model never shows it on Mac): calls pause the recording (RF-3, RF-8).
    private var doNotDisturbTip: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "moon.fill")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 6) {
                Text("Tip: turn on Do Not Disturb while recording. Calls pause the recording.")
                    .font(.footnote)
                Button("Got It", action: recordingViewModel.dismissDoNotDisturbTip)
                    .font(.footnote.weight(.semibold))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .padding(.top, 8)
    }

    // Done button is needed on Mac, where sheets cannot be dismissed by swiping.
    private var sourceSheet: some View {
        NavigationStack {
            AudioSourceSelectionView()
                .navigationTitle("Audio Source")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isShowingSourceSheet = false }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
        .environmentObject(audioSourceViewModel)
        .environment(\.recordingViewModel, recordingViewModel)
    }

    private var sessionsTab: some View {
        SessionLibraryView(
            viewModel: libraryViewModel,
            isRecordingActive: recordingViewModel.state.hasActiveRecording,
            onOpenSettings: { isShowingSettings = true }
        ) {
            // REC/PAUSED or the countdown stays visible while a recording exists (recording RF-4).
            if recordingViewModel.state.hasActiveRecording {
                RecordingIndicator(
                    state: recordingViewModel.state,
                    elapsedSeconds: recordingViewModel.liveInfo.elapsedSeconds
                ) { selectedTab = .record }
                .padding(.horizontal)
                .padding(.top, 4)
            }
        }
    }
}

#Preview("Record tab") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewIdle)
}

#Preview("Idle, mono clipping") {
    ContentView(audioSourceViewModel: .previewMono, recordingViewModel: .previewIdleMonoClipping)
}

#Preview("Countdown") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewCountdown)
}

#Preview("Recording, DND tip") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewRecording)
}

#Preview("Paused by user") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewPausedByUser)
}

#Preview("Paused, device disconnected") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewPausedDisconnected)
}

#Preview("Paused by a call") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewPausedInterruption)
}

#Preview("Low storage warning") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewLowStorage)
}

#Preview("Saved notice") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewSaved)
}

#Preview("Recovered notice") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewRecovered)
}

#Preview("Record tab, no input") {
    ContentView(audioSourceViewModel: .previewNoInput, recordingViewModel: .preview(levels: []))
}

#Preview("Record tab, auto-selected external") {
    ContentView(audioSourceViewModel: .previewAutoSelectedExternal, recordingViewModel: .previewIdle)
}

#Preview("Record tab, fallback after disconnect") {
    ContentView(audioSourceViewModel: .previewFallbackToBuiltIn, recordingViewModel: .preview(levels: [.silent]))
}

#Preview("Record tab (Spanish)") {
    ContentView(audioSourceViewModel: .previewStereo, recordingViewModel: .previewRecording)
        .environment(\.locale, Locale(identifier: "es"))
}
