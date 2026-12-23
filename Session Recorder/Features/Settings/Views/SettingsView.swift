import SwiftUI

/// Settings (spec RF-1): Recording, Library and Appearance. Changes apply and are saved immediately.
/// Mac: the standard Settings window (⌘,). iPhone/iPad: a sheet with Done, opened from the gear button.
struct SettingsView: View {
    @EnvironmentObject private var store: AppSettingsStore
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    /// Read so that the Live Activity row is up to date when the user returns from iOS Settings.
    @Environment(\.scenePhase) private var scenePhase
    #endif
    /// Shows Done (iPhone/iPad sheet).
    var showsDoneButton = false

    var body: some View {
        NavigationStack {
            Form {
                recordingSection
                librarySection
                exportSection
                appearanceSection
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(width: 540, height: 640)
        #endif
    }

    // MARK: Recording

    private var recordingSection: some View {
        Section {
            Picker("Meter style", selection: $store.settings.meterStyle) {
                ForEach(MeterStyle.allCases) { Text($0.title).tag($0) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                OptionLabel("Peak hold", hint: "Marks the loudest recent peak.")
                Spacer(minLength: 8)
                Picker("Peak hold", selection: $store.settings.peakHold) {
                    ForEach(PeakHold.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                OptionLabel("Fade at pause", hint: "Avoids a click when you pause.")
                Spacer(minLength: 8)
                Picker("Fade at pause", selection: $store.settings.pauseFade) {
                    ForEach(PauseFade.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            #if os(iOS)
            Toggle("Keep screen on while recording", isOn: $store.settings.keepScreenOn)
            liveActivityRow
            #endif
            CountdownField(seconds: $store.settings.countdownSeconds)
            NamePrefixField(prefix: $store.settings.namePrefix)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                OptionLabel("Recording time limit", hint: "Stops and saves automatically.")
                Spacer(minLength: 8)
                Picker("Recording time limit", selection: $store.settings.timeLimit) {
                    ForEach(RecordingTimeLimit.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                OptionLabel("Low storage warning", hint: "Recording time left.")
                Spacer(minLength: 8)
                Picker("Low storage warning", selection: $store.settings.lowStorageWarning) {
                    ForEach(LowStorageWarning.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        } header: {
            Text("Recording")
        }
    }

    #if os(iOS)
    /// Live Activity on or off (live-activity RF-8); explains when iOS itself does not allow it.
    @ViewBuilder
    private var liveActivityRow: some View {
        let isAllowed = scenePhase != .background && RecordingActivityService.isAllowedBySystem
        Toggle(isOn: Binding(
            get: { store.settings.liveActivity == true },
            set: { store.settings.liveActivity = $0 }
        )) {
            OptionLabel("Live Activity", hint: "Shows the recording on the Lock Screen and in the Dynamic Island.")
        }
        if store.settings.liveActivity == true, !isAllowed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Live Activities are turned off for Session Recorder in iOS Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Open Settings") { SystemSettingsLink.openAudioInputSettings() }
            }
        }
    }
    #endif

    // MARK: Library

    /// Where sessions are kept (sessions-folder RF-1, RF-2).
    private var librarySection: some View {
        Section("Library") {
            SessionsFolderRows()
        }
    }

    /// Default share/export format (settings RF-10).
    private var exportSection: some View {
        Section {
            Picker("Export format", selection: exportFormatBinding) {
                Text("Last Used").tag(ExportFormat?.none)
                ForEach(ExportFormat.allCases) { Text($0.title).tag(Optional($0)) }
            }
            if case .fixed(let choice) = store.settings.exportDefault, choice.format == .aac {
                Picker("AAC bitrate", selection: aacBitrateBinding) {
                    ForEach(AACBitrate.allCases) { Text($0.title).tag($0) }
                }
            }
        } header: {
            Text("Export")
        } footer: {
            Text("You can change it before sharing.")
        }
    }

    /// nil = Last Used; a format = fixed default (RF-10).
    private var exportFormatBinding: Binding<ExportFormat?> {
        Binding(
            get: {
                if case .fixed(let choice) = store.settings.exportDefault { return choice.format }
                return nil
            },
            set: { format in
                guard let format else {
                    store.settings.exportDefault = .lastUsed
                    return
                }
                var choice = ExportChoice.default
                if case .fixed(let current) = store.settings.exportDefault { choice = current }
                choice.format = format
                store.settings.exportDefault = .fixed(choice)
            }
        )
    }

    private var aacBitrateBinding: Binding<AACBitrate> {
        Binding(
            get: {
                if case .fixed(let choice) = store.settings.exportDefault { return choice.aacBitrate }
                return ExportChoice.default.aacBitrate
            },
            set: { bitrate in
                guard case .fixed(var choice) = store.settings.exportDefault else { return }
                choice.aacBitrate = bitrate
                store.settings.exportDefault = .fixed(choice)
            }
        )
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: $store.settings.theme) {
                ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
            }
            Picker("Waveform", selection: $store.settings.waveformStyle) {
                ForEach(WaveformStyle.allCases) { Text($0.title).tag($0) }
            }
        }
    }
}

/// Option title with a short hint below it (settings RF-1). Placed in an HStack with the picker on the right
/// (a multi-line Picker label, or LabeledContent, put the menu below or next to the text on iPhone).
private struct OptionLabel: View {
    let title: LocalizedStringKey
    let hint: LocalizedStringKey

    init(_ title: LocalizedStringKey, hint: LocalizedStringKey) {
        self.title = title
        self.hint = hint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Countdown before recording (recording-countdown RF-6): typed or changed with the stepper; 0 turns it off.
private struct CountdownField: View {
    @Binding var seconds: Int
    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        // The hint is below the whole row: next to the stepper it was too narrow on iPhone.
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text("Countdown")
                Spacer(minLength: 8)
                TextField("Countdown", text: $text, prompt: Text(verbatim: "\(seconds)"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 44)
                    .focused($isEditing)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .onChange(of: text) { save() }
                    .onChange(of: isEditing) { _, editing in
                        // Empty or invalid text: show the value that was kept.
                        if !editing { text = "\(seconds)" }
                    }
                Text(verbatim: "s")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Stepper("Countdown", value: $seconds, in: 0...SettingsLogic.maximumCountdownSeconds)
                    .labelsHidden()
                    .accessibilityValue(Text(verbatim: "\(seconds)"))
                    .padding(.leading, 8)
            }
            Text(seconds == 0 ? "Off" : "Time before recording starts.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onAppear { text = "\(seconds)" }
        .onChange(of: seconds) { _, newValue in
            if SettingsLogic.countdownSeconds(from: text) != newValue { text = "\(newValue)" }
        }
    }

    private func save() {
        guard let valid = SettingsLogic.countdownSeconds(from: text) else { return }
        if valid != seconds { seconds = valid }
        // Above the maximum: show the value that is used.
        if let typed = Int(text), typed != valid { text = "\(valid)" }
    }
}

/// Session name prefix (RF-7): edited as text, saved only when valid; the message explains invalid values.
private struct NamePrefixField: View {
    @Binding var prefix: String
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text("Session name")
                Spacer(minLength: 8)
                TextField("Session name", text: $text, prompt: Text(verbatim: "Session"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .onSubmit(save)
                    .onChange(of: text) { save() }
            }
            if case .failure(let error) = SettingsLogic.validatePrefix(text) {
                Text(error.message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else {
                Text("New session names: \(prefix) 2026-11-14 22.30.15")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { text = prefix }
    }

    private func save() {
        if case .success(let valid) = SettingsLogic.validatePrefix(text), valid != prefix {
            prefix = valid
        }
    }
}
