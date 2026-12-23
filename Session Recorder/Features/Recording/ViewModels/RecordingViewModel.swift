import Accessibility
import Combine
import Foundation
import os
#if os(iOS)
import UIKit
#endif

/// Live meter levels (~30 updates per second). Kept out of `RecordingViewModel` so views observing it
/// (Record tab, source sheet with open menus) are not rebuilt on every level update; only the meters observe this.
@MainActor
final class LevelMeterModel: ObservableObject {
    /// One level per recorded channel: mono 1, stereo left then right.
    @Published fileprivate(set) var levels: [ChannelLevel] = []
}

/// Coordinates capture, files, settings and the selected source (plan §5):
/// live level meters (RF-2), quality (RF-1) and the recording state machine (RF-3–RF-6).
@MainActor
final class RecordingViewModel: ObservableObject {
    @Published private(set) var state: RecordingState = .idle
    /// Elapsed time, file size and remaining time; updated every second while recording or paused (RF-4).
    @Published private(set) var liveInfo: RecordingLiveInfo = .zero
    @Published private(set) var notice: RecordingNotice?
    /// Live levels for the meters (observed only by the meter view).
    let meters = LevelMeterModel()
    /// Sends the name of each session saved or recovered, so the session library can refresh.
    let sessionSaved = PassthroughSubject<String, Never>()
    /// Number of metered channels (0 when meters are hidden); changes only when the source changes.
    @Published private(set) var meteredChannelCount = 0
    /// Quality for the next (or current) recording on the selected device (RF-1).
    @Published private(set) var quality: RecordingQuality?
    @Published private(set) var offeredQualities: [RecordingQuality] = []
    /// iPhone/iPad: tip to turn on Do Not Disturb, shown during recordings until dismissed once (RF-3).
    @Published private(set) var showsDoNotDisturbTip = false
    /// The session library is playing (library RF-2): idle meters stop and Record is unavailable.
    @Published private(set) var isPlaybackActive = false
    /// iOS: a call or another app has the audio input (RF-8); recording and resuming wait for it to end.
    @Published private(set) var isInputInterrupted = false

    let capture: AudioCaptureService
    let fileStore: SessionFileStore
    private let settings: RecordingSettingsRepository
    private let logger = Logger(subsystem: "SessionRecorder", category: "Recording")
    private(set) weak var audioSource: AudioSourceSelectionViewModel?
    private var lastClipDates: [Date?] = []
    /// Held peak per channel (settings RF-3).
    private var heldPeaks: [SettingsLogic.HeldPeak?] = []
    /// App settings (peak hold now; more options in later tasks). Set by ContentView.
    private(set) weak var settingsStore: AppSettingsStore?
    /// Last hardware rate requested, to avoid asking again on every source change.
    private var appliedSampleRate: (deviceID: String, rate: Double)?
    private var cancellables: Set<AnyCancellable> = []
    /// Recovery of interrupted recordings already ran in this process (RF-8).
    static var hasRecoveredInterruptedRecordings = false

    // Current recording (nil while idle).
    private var writer: RecordingFileWriter?
    private var recordingStartDate: Date?
    /// Name prefix captured when the recording started (settings RF-7).
    private var recordingNamePrefix = "Session"
    /// Device being recorded; the source stays locked to it until stop (RF-8).
    private(set) var recordingDeviceID: String?
    /// Device name for notices (the device is no longer listed once it disconnects).
    private(set) var recordingDeviceName: String?
    /// The recording device disconnected; capture restarts when it reconnects (see +Interruptions).
    var isWaitingForDeviceReconnect = false
    /// The ~10 min low-storage warning is shown once per recording (RF-8).
    var isLowStorageWarningShown = false
    /// Time limit of this recording (settings RF-8); see `SettingsLogic.effectiveTimeLimit`.
    var recordingTimeLimit: RecordingTimeLimit = .off
    /// Detects that no usable audio arrives while the state is REC.
    private var audioArrival = RecordingLogic.AudioArrivalCheck(count: 0)
    /// The system recommended continuing after an interruption, but it was not possible yet.
    var wantsResumeAfterInterruption = false
    /// Capture is being started again before resuming; Resume is unavailable meanwhile.
    @Published private var isRestartingCapture = false
    private var liveInfoTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var countdownStart: ContinuousClock.Instant?
    #if os(iOS)
    /// Recording on the Lock Screen and in the Dynamic Island (see +LiveActivity).
    let liveActivity = RecordingActivityService()
    /// Recorded time of the most recent clip, the one the Live Activity shows, and when that was updated.
    var lastClipSeconds: TimeInterval?
    var shownClipSeconds: TimeInterval?
    var lastClipUpdate: Date?
    #endif
    /// Previews only: display state is set directly; no capture, files or source observation.
    private var isPreview = false
    /// Previews only: whether Resume is possible (replaces the device/interruption check).
    private var previewCanResume = false
    /// Windows showing the Record tab in the foreground. Idle meters run only while there is one (recording
    /// plan §3, NFR-6); this also keeps input capture from running next to library playback.
    private var windowsShowingMeters: Set<UUID> = []
    /// Library whose playback owns the audio session (one for all windows).
    weak var playbackOwner: SessionLibraryViewModel?
    #if os(macOS)
    /// Keeps the Mac from idle-sleeping while a recording exists (RF-7).
    private var sleepPreventionActivity: NSObjectProtocol?
    #endif

    init(
        capture: AudioCaptureService? = nil,
        fileStore: SessionFileStore? = nil,
        settings: RecordingSettingsRepository? = nil
    ) {
        self.capture = capture ?? AudioCaptureService()
        self.fileStore = fileStore ?? SessionFileStore()
        self.settings = settings ?? RecordingSettingsRepository()
        bindCapture()
    }

    /// Sessions folder in use (sessions-folder RF-4). Set by ContentView before `attach(audioSource:)`, so
    /// recovered recordings also go to the chosen folder.
    private(set) weak var foldersStore: SessionsFolderStore?

    func attach(folders: SessionsFolderStore) {
        foldersStore = folders
    }

    /// Folder for a session being saved now (re-checked: a drive may have been unplugged).
    var sessionsFolderForSaving: URL? {
        foldersStore?.refreshAvailability()
        return foldersStore?.currentURL
    }

    func attach(settings: AppSettingsStore) {
        guard settingsStore !== settings else { return }
        settingsStore = settings
        #if os(iOS)
        // "Keep screen on" applies at once, also during a recording (settings RF-5).
        settings.$settings
            .map(\.keepScreenOn)
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                preventIdleSleep(state.hasActiveRecording)
            }
            .store(in: &cancellables)
        // The Live Activity also appears or disappears at once (live-activity RF-8).
        settings.$settings
            .map(\.liveActivity)
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshLiveActivity() }
            .store(in: &cancellables)
        #endif
    }

    /// Peak hold "Until Reset": tapping the meters clears the held peaks (settings RF-3).
    func resetHeldPeaks() {
        heldPeaks = Array(repeating: nil, count: heldPeaks.count)
    }

    /// Connects to the shared source selection; meters and quality follow it. Safe to call more than once.
    func attach(audioSource: AudioSourceSelectionViewModel) {
        guard self.audioSource !== audioSource else { return }
        if isPreview {
            self.audioSource = audioSource
            return
        }
        recoverInterruptedRecordingsOnce()
        self.audioSource = audioSource
        // objectWillChange fires before the change; receiving on the run loop reads the new values.
        audioSource.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sourceDidChange() }
            .store(in: &cancellables)
        sourceDidChange()
    }

    /// Library playback starts/ends: capture stops so the audio session can switch to playback, and
    /// restarts afterwards. Never called while a recording exists (playback is disabled then).
    func setPlaybackActive(_ active: Bool) {
        guard isPlaybackActive != active else { return }
        isPlaybackActive = active
        sourceDidChange()
    }

    /// The Record tab of a window became visible or hidden (other tab, background, window closed). A recording
    /// in progress is not affected: it continues in the background and without windows (RF-7).
    func setMetersVisible(_ visible: Bool, inWindow windowID: UUID) {
        let hadWindows = !windowsShowingMeters.isEmpty
        if visible {
            windowsShowingMeters.insert(windowID)
        } else {
            windowsShowingMeters.remove(windowID)
        }
        if hadWindows != !windowsShowingMeters.isEmpty { sourceDidChange() }
    }

    /// A window became active: a recording paused by a call that could not continue in the background does now.
    func appDidBecomeActive() {
        resumeAfterInterruption()
        refreshLiveActivity()
    }

    /// iOS: the audio session switches to playback, so capture stops while the library plays.
    /// Mac: input and output are independent; stopping the capture device while it may also be the output
    /// caused a brief crackle, so meters keep running (Record stays unavailable while playing).
    private var stopsMetersForPlayback: Bool {
        #if os(iOS)
        isPlaybackActive
        #else
        false
        #endif
    }

    // MARK: Availability (RF-3)

    /// Record button enabled: idle, valid source, permission granted.
    var canRecord: Bool {
        state == .idle && meteringSource != nil && !isInputInterrupted && !isPlaybackActive
    }

    /// Resume enabled while paused, with the recording device back and no call in progress (RF-8).
    var canResume: Bool {
        RecordingLogic.canResume(
            state: state,
            isRecordingDeviceConnected: isPreview ? previewCanResume : isRecordingDeviceReady && !isInputInterrupted && !isRestartingCapture
        )
    }

    // MARK: Quality (RF-1)

    func selectQuality(_ newQuality: RecordingQuality) {
        if isPreview {
            quality = newQuality
            return
        }
        guard !state.hasActiveRecording, offeredQualities.contains(newQuality),
              let deviceID = audioSource?.selectedDeviceID else { return }
        quality = newQuality
        settings.saveQuality(newQuality, for: deviceID)
        applySampleRate()
    }

    private func updateQuality() {
        guard let device = audioSource?.selectedDevice else {
            offeredQualities = []
            quality = nil
            return
        }
        offeredQualities = RecordingLogic.offeredQualities(deviceSupportedRates: device.supportedSampleRates)
        quality = RecordingLogic.resolveQuality(saved: settings.quality(for: device.id), offered: offeredQualities)
        applySampleRate()
    }

    /// Runs the device at the quality's rate so the recording is not resampled (when the device supports it).
    private func applySampleRate() {
        // While the session is changing, supported rates may not be probed yet; applied when it finishes.
        guard let audioSource, !audioSource.service.isRoutingInput,
              let device = audioSource.selectedDevice, let quality,
              device.supportedSampleRates.contains(where: { abs($0 - quality.sampleRate) < 1 }) else { return }
        if let appliedSampleRate, appliedSampleRate.deviceID == device.id, appliedSampleRate.rate == quality.sampleRate {
            return
        }
        appliedSampleRate = (device.id, quality.sampleRate)
        audioSource.service.preferSampleRate(quality.sampleRate, deviceID: device.id)
    }

    // MARK: Recording (RF-3–RF-6)

    /// Record: checks that recording is possible, then counts down (recording-countdown RF-1) or starts at once.
    func startRecording() {
        guard state == .idle, !isPreview else { return }
        notice = nil
        if let error = prepareToRecord() {
            notice = RecordingNotice(kind: .startFailed(error))
            return
        }
        let seconds = settingsStore?.settings.countdownSeconds ?? AppSettings.defaults.countdownSeconds
        if seconds > 0 {
            startCountdown(seconds: seconds)
        } else if let error = beginRecording() {
            notice = RecordingNotice(kind: .startFailed(error))
        }
    }

    /// Checks permission, source and storage, and makes sure capture is running. Returns why it cannot record.
    private func prepareToRecord() -> RecordingStartError? {
        let source = meteringSource
        let remaining = quality.map {
            RecordingLogic.remainingSeconds(
                freeBytes: fileStore.freeBytes(),
                bytesPerSecond: RecordingLogic.bytesPerSecond(quality: $0, channelCount: max(source?.channelNumbers.count ?? 0, 1))
            )
        } ?? 0
        if let error = RecordingLogic.startError(
            permission: audioSource?.permissionState ?? .unknown,
            hasValidSource: source != nil && quality != nil,
            remainingSeconds: remaining
        ) {
            return error
        }
        // Meters may be off (e.g. ⌘R from the Sessions tab on Mac): start capture for the recording.
        if !capture.isRunning, let source {
            try? capture.start(deviceID: source.deviceID, channelNumbers: source.channelNumbers)
        }
        return capture.isRunning ? nil : .deviceUnavailable
    }

    /// Creates the file and starts writing. Call after `prepareToRecord`. Returns why it could not start.
    private func beginRecording() -> RecordingStartError? {
        guard let source = meteringSource, let quality else { return .noValidSource }
        let channelCount = source.channelNumbers.count
        let startDate = Date()
        let writer: RecordingFileWriter
        do {
            writer = try fileStore.createRecording(startDate: startDate, quality: quality, channelCount: channelCount)
        } catch {
            logger.error("Cannot create recording file: \(error.localizedDescription, privacy: .public)")
            return .cannotCreateFile
        }

        self.writer = writer
        recordingStartDate = startDate
        // The prefix in effect when recording starts names the session, even if Settings change meanwhile.
        recordingNamePrefix = currentNamePrefix
        isLowStorageWarningShown = false
        isWaitingForDeviceReconnect = false
        wantsResumeAfterInterruption = false
        recordingTimeLimit = settingsStore?.settings.timeLimit ?? .off
        capture.startWriting(to: writer)
        // After a countdown the check goes on, so missing audio is reported counting from the tap.
        if state == .idle { resetAudioArrival() }
        state = .recording
        lockSource()
        // Before the update below, which can already end the recording.
        liveActivityRecordingStarted()
        #if os(iOS)
        showsDoNotDisturbTip = !settings.isDoNotDisturbTipDismissed
        #endif
        // Started first: the update can already end the recording (no audio arrived during the countdown).
        startLiveInfoUpdates()
        updateLiveInfo()
        return nil
    }

    /// The source stays locked to the current device, and the device awake, until the recording ends.
    private func lockSource() {
        recordingDeviceID = audioSource?.selectedDeviceID
        recordingDeviceName = audioSource?.devices.first(where: { $0.id == recordingDeviceID })?.displayLabel
        audioSource?.isSourceLocked = true
        preventIdleSleep(true)
    }

    private func unlockSource() {
        recordingDeviceID = nil
        recordingDeviceName = nil
        audioSource?.isSourceLocked = false
        preventIdleSleep(false)
        // Source changes were ignored meanwhile; apply the current source now.
        sourceDidChange()
    }

    // MARK: Countdown (recording-countdown)

    /// Counts down and then starts recording. Capture keeps running, so it also works with the device locked.
    func startCountdown(seconds: Int) {
        guard state == .idle, seconds > 0 else { return }
        resetAudioArrival()
        state = .countdown(secondsLeft: seconds)
        lockSource()
        AccessibilityNotification.Announcement(RecordingLogic.formatCountdown(seconds)).post()
        let start = ContinuousClock.now
        countdownStart = start
        countdownTask = Task { [weak self] in
            var elapsed = 0
            while elapsed < seconds {
                try? await Task.sleep(until: start + .seconds(elapsed + 1), clock: .continuous)
                guard !Task.isCancelled else { return }
                // After a delay the missed seconds are skipped: checking them all at once would look like
                // missing audio.
                let passed = Int((ContinuousClock.now - start) / .seconds(1))
                elapsed = min(max(elapsed + 1, passed), seconds)
                self?.countdownTick(secondsLeft: seconds - elapsed)
            }
        }
    }

    private func countdownTick(secondsLeft: Int) {
        guard case .countdown = state else { return }
        if audioArrival.isAudioMissing(count: capture.receivedBufferCount, limit: RecordingLogic.noAudioTimeoutSeconds) {
            logger.error("No audio is arriving")
            // The next attempt starts capture again.
            capture.stop()
            endCountdown(notice: RecordingNotice(kind: .startFailed(.deviceUnavailable)))
        } else if secondsLeft > 0 {
            state = .countdown(secondsLeft: secondsLeft)
        } else if let error = prepareToRecord() ?? beginRecording() {
            endCountdown(notice: RecordingNotice(kind: .startFailed(error)))
        } else {
            countdownTask = nil
        }
    }

    /// Cancel button, ⌘R or Esc: back to idle without a file or a notice.
    func cancelCountdown() {
        guard let countdownStart,
              ContinuousClock.now - countdownStart >= .seconds(RecordingLogic.countdownCancelDelaySeconds) else { return }
        endCountdown(notice: nil)
    }

    /// Back to idle without recording; `notice` says why when the user did not cancel it.
    func endCountdown(notice: RecordingNotice?) {
        guard case .countdown = state else { return }
        countdownTask?.cancel()
        countdownTask = nil
        state = .idle
        unlockSource()
        self.notice = notice
    }

    func pauseRecording() {
        pause(reason: .user)
    }

    /// Space while a recording exists: pause, or resume when possible (RF-9).
    func togglePauseFromKeyboard() {
        switch state {
        case .recording: pauseRecording()
        case .paused: resumeRecording()
        case .idle, .countdown: break
        }
    }

    /// Pauses writing; automatic pauses (disconnect, interruption) also come through here.
    func pause(reason: RecordingPauseReason) {
        guard state == .recording else { return }
        // Only a user pause fades out; after a disconnect/interruption there is no more input to fade.
        capture.setWritingPaused(true, fadeSeconds: reason == .user ? pauseFadeSeconds : 0)
        state = .paused(reason)
        liveActivityStateChanged()
    }

    /// Valid name prefix from Settings (settings RF-7); "Session" if missing or invalid.
    var currentNamePrefix: String {
        guard let prefix = settingsStore?.settings.namePrefix,
              case .success(let valid) = SettingsLogic.validatePrefix(prefix) else { return "Session" }
        return valid
    }

    /// Fade at pause/resume from Settings (RF-4).
    private var pauseFadeSeconds: Double {
        settingsStore?.settings.pauseFade.seconds ?? 0
    }

    func resumeRecording() {
        guard canResume else { return }
        // Capture is known to be stopped, or stopped delivering audio: start it again before showing REC.
        guard state == .paused(.noAudio) || !capture.isRunning else {
            continueRecording()
            return
        }
        isRestartingCapture = true
        Task {
            let started = await capture.restartCapture()
            isRestartingCapture = false
            // Stopped, or the device disconnected, meanwhile.
            guard canResume else { return }
            if started {
                continueRecording()
            } else {
                show(RecordingNotice(kind: .noAudio))
            }
        }
    }

    private func continueRecording() {
        capture.setWritingPaused(false, fadeSeconds: pauseFadeSeconds)
        wantsResumeAfterInterruption = false
        resetAudioArrival()
        state = .recording
        liveActivityStateChanged()
        // These notices ask for what just happened.
        if [.interrupted, .interruptionEnded, .noAudio].contains(notice?.kind) { dismissNotice() }
    }

    private func resetAudioArrival() {
        audioArrival = RecordingLogic.AudioArrivalCheck(count: capture.receivedBufferCount)
    }

    /// Called every second: REC must not stay on while no audio is written (RF-3, RF-8).
    private func checkAudioArrival() {
        guard state == .recording,
              audioArrival.isAudioMissing(count: capture.receivedBufferCount, limit: RecordingLogic.noAudioTimeoutSeconds)
        else { return }
        logger.error("No audio is arriving")
        if let writer, writer.framesWritten == 0 {
            // Never started: no empty recording is left behind, and the next attempt starts capture again.
            capture.stop()
            finishRecording { _ in RecordingNotice(kind: .startFailed(.deviceUnavailable)) }
        } else {
            pause(reason: .noAudio)
            show(RecordingNotice(kind: .noAudio))
        }
    }

    /// Finishes the file and saves the session with a date-based name (RF-6).
    func stopRecording() {
        finishRecording { name in name.map { RecordingNotice(kind: .saved(sessionName: $0)) } }
    }

    /// Stops at once and saves in the background (saving can copy several GB to another drive).
    /// `makeNotice` gets the saved session name, or nil when there was no audio to save.
    /// `automaticStop` is nil when the user stopped, or when the recording never started.
    func finishRecording(
        automaticStop: AutomaticStopReason? = nil,
        notice makeNotice: @escaping (String?) -> RecordingNotice?
    ) {
        guard state.hasActiveRecording, let writer, let startDate = recordingStartDate else { return }
        capture.stopWriting()
        writer.close()
        liveInfoTask?.cancel()
        liveInfoTask = nil
        let hasAudio = writer.framesWritten > 0
        let prefix = recordingNamePrefix
        liveActivityRecordingStopped(reason: automaticStop)

        self.writer = nil
        recordingStartDate = nil
        isWaitingForDeviceReconnect = false
        wantsResumeAfterInterruption = false
        state = .idle
        liveInfo = .zero
        showsDoNotDisturbTip = false
        unlockSource()

        guard hasAudio else {
            try? FileManager.default.removeItem(at: writer.url)
            notice = makeNotice(nil)
            return
        }
        save(writer.url, startDate: startDate, prefix: prefix, notice: makeNotice)
    }

    private func save(_ url: URL, startDate: Date, prefix: String, notice makeNotice: @escaping (String?) -> RecordingNotice?) {
        let appFolder = fileStore.sessionsDirectory
        let directory = sessionsFolderForSaving ?? appFolder
        let isChosenFolderUnavailable = foldersStore?.isChosenFolderUnavailable == true
        notice = nil
        // Usually instant; only a copy to another drive takes long enough to say so.
        let progressNotice = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, state == .idle else { return }
            show(RecordingNotice(kind: .saving))
        }
        let endBackgroundWork = beginBackgroundWork()
        Task {
            defer { endBackgroundWork() }
            do {
                let saved = try await Task.detached(priority: .userInitiated) {
                    try SessionFileStore.save(url, startDate: startDate, prefix: prefix, directory: directory, appFolder: appFolder)
                }.value
                progressNotice.cancel()
                // The chosen folder could not be used: say where the session went (sessions-folder RF-5).
                notice = saved.usedAppFolderInstead || isChosenFolderUnavailable
                    ? RecordingNotice(kind: .savedInAppFolder(sessionName: saved.name))
                    : makeNotice(saved.name)
                sessionSaved.send(saved.name)
            } catch {
                // The file stays in progress and is saved on the next launch (RF-8), so nothing is lost.
                progressNotice.cancel()
                logger.error("Cannot save session: \(error.localizedDescription, privacy: .public)")
                notice = RecordingNotice(kind: .saveFailed)
            }
        }
    }

    /// iPhone/iPad: asks for time to finish saving if the app goes to the background. If the time runs out, the
    /// recording is still in progress on disk and is saved on the next launch.
    func beginBackgroundWork() -> () -> Void {
        #if os(iOS)
        var identifier = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(identifier)
            identifier = .invalid
        }
        identifier = UIApplication.shared.beginBackgroundTask(withName: "Save session") {
            MainActor.assumeIsolated { end() }
        }
        return end
        #else
        return {}
        #endif
    }

    func dismissNotice() {
        notice = nil
    }

    /// The tip never appears again after this (RF-3).
    func dismissDoNotDisturbTip() {
        settings.dismissDoNotDisturbTip()
        showsDoNotDisturbTip = false
    }

    func show(_ notice: RecordingNotice) {
        self.notice = notice
    }

    /// Previews only (see RecordingViewModel+Preview): shows a state without capture or files.
    func applyPreview(
        state: RecordingState,
        liveInfo: RecordingLiveInfo,
        notice: RecordingNotice?,
        levels: [ChannelLevel],
        quality: RecordingQuality,
        offeredQualities: [RecordingQuality],
        canResume: Bool,
        showsDoNotDisturbTip: Bool
    ) {
        isPreview = true
        self.state = state
        self.liveInfo = liveInfo
        self.notice = notice
        meters.levels = levels
        meteredChannelCount = levels.count
        self.quality = quality
        self.offeredQualities = offeredQualities
        previewCanResume = canResume
        self.showsDoNotDisturbTip = showsDoNotDisturbTip
    }

    // MARK: Mac sleep (RF-7)

    /// Mac: no idle system sleep while a recording exists or is about to start (RF-7). iPhone/iPad: keep the screen on while
    /// recording when enabled in Settings (settings RF-5); the recording continues if the device is locked anyway.
    private func preventIdleSleep(_ prevent: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = prevent && (settingsStore?.settings.keepScreenOn ?? false)
        #endif
        #if os(macOS)
        if prevent, sleepPreventionActivity == nil {
            sleepPreventionActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled, .userInitiated],
                reason: "Recording a session"
            )
        } else if !prevent, let sleepPreventionActivity {
            ProcessInfo.processInfo.endActivity(sleepPreventionActivity)
            self.sleepPreventionActivity = nil
        }
        #endif
    }

    // MARK: Live info (RF-4)

    private func startLiveInfoUpdates() {
        liveInfoTask?.cancel()
        liveInfoTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.updateLiveInfo()
            }
        }
    }

    private func updateLiveInfo() {
        guard let writer else { return }
        let bytesPerSecond = RecordingLogic.bytesPerSecond(quality: writer.quality, channelCount: writer.channelCount)
        liveInfo = RecordingLiveInfo(
            elapsedSeconds: writer.elapsedSeconds,
            fileSizeBytes: writer.fileSizeBytes,
            remainingSeconds: RecordingLogic.remainingSeconds(freeBytes: fileStore.freeBytes(), bytesPerSecond: bytesPerSecond)
        )
        checkStorage(remainingSeconds: liveInfo.remainingSeconds)
        checkAudioArrival()
        updateLiveActivityClip()
    }

    /// Recorded time so far, without paused time.
    var recordedSeconds: TimeInterval { writer?.elapsedSeconds ?? 0 }

    // MARK: Source and meters (RF-2)

    /// Device ID and channel numbers (selection order) of a valid, permitted source; nil otherwise.
    private var meteringSource: (deviceID: String, channelNumbers: [Int])? {
        guard let audioSource, let deviceID = audioSource.selectedDeviceID,
              case .selected(_, _, let channelNumbers) = audioSource.sourceSummary,
              !channelNumbers.isEmpty else { return nil }
        return (deviceID, channelNumbers)
    }

    private func sourceDidChange() {
        guard !isPreview else { return }
        // The source is locked while recording; capture keeps the recording device and channels.
        guard !state.hasActiveRecording else {
            recordingSourceDidChange()
            return
        }
        updateQuality()
        updateMetering()
    }

    private func updateMetering() {
        // iOS: the engine is stopped while the session changes (route, rate, channels) and restarted
        // once with the final format, instead of restarting on every intermediate change.
        guard !windowsShowingMeters.isEmpty, !stopsMetersForPlayback, let source = meteringSource, audioSource?.service.isRoutingInput != true else {
            capture.stop()
            return
        }
        do {
            try capture.start(deviceID: source.deviceID, channelNumbers: source.channelNumbers)
        } catch {
            logger.error("Cannot start level meters: \(String(describing: error), privacy: .public)")
            capture.stop()
        }
    }

    private func bindCapture() {
        capture.$peaks
            .sink { [weak self] peaks in self?.updateLevels(peaks: peaks) }
            .store(in: &cancellables)
        capture.$isInterrupted
            .sink { [weak self] interrupted in
                self?.isInputInterrupted = interrupted
            }
            .store(in: &cancellables)
        capture.events
            .sink { [weak self] event in self?.handleCaptureEvent(event) }
            .store(in: &cancellables)
    }

    private func updateLevels(peaks: [Float], now: Date = Date()) {
        if lastClipDates.count != peaks.count {
            lastClipDates = Array(repeating: nil, count: peaks.count)
            heldPeaks = Array(repeating: nil, count: peaks.count)
        }
        let hold = settingsStore?.settings.peakHold ?? .off
        if meteredChannelCount != peaks.count {
            meteredChannelCount = peaks.count
        }
        meters.levels = peaks.enumerated().map { index, peak in
            if RecordingLogic.isClipping(peak: peak) {
                lastClipDates[index] = now
                #if os(iOS)
                if state == .recording { lastClipSeconds = recordedSeconds }
                #endif
            }
            heldPeaks[index] = SettingsLogic.heldPeak(previous: heldPeaks[index], peak: peak, now: now, hold: hold)
            return ChannelLevel(
                peak: peak,
                isClipping: RecordingLogic.isClipIndicatorVisible(lastClipDate: lastClipDates[index], now: now),
                heldPeak: heldPeaks[index]?.value
            )
        }
    }
}
