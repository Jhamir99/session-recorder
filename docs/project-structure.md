# Project Structure — Session Recorder

This document describes the repository layout and feature code organization. Keep it durable and high-signal; update it when structure changes.

## Repository layout
- `AGENTS.md` — canonical agent instructions for this repo.
- `README.md` — project overview and product vision (scope, planned features, open questions).
- `Session Recorder.xcodeproj/` — Xcode project (scheme/target: `Session Recorder`).
- `Session Recorder/Localizable.xcstrings`, `Session Recorder/InfoPlist.xcstrings` — String Catalogs (English source + Spanish).
- `Session-Recorder-Info.plist` — Info.plist keys that cannot be generated from build settings (iOS `UIBackgroundModes = audio`, Files visibility `UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`); merged with the generated Info.plist.
- `Session Recorder/` — app source root used by the Xcode target (synchronized root group).
- `Session RecorderWidgets/` — widget extension (iOS only) with the Live Activity UI; shares `RecordingActivityAttributes.swift` with the app. Its Info.plist is `Session-Recorder-Widgets-Info.plist`.
- `Session RecorderTests/` — unit tests (target `Session RecorderTests`): pure logic and session files in temporary folders; run on an iOS Simulator.
- `.github/workflows/ci.yml` — CI: macOS build and unit tests on an iOS Simulator.
- `docs/` — project-level documentation (e.g., `constitution.md`, `project-structure.md`).
- `specs/<feature>/` — feature specs, plans, and tasks (what/why/acceptance; plans map files and RFs).

## App source layout
- `Session Recorder/MyApp.swift` — app entry (`@main`) and menu commands.
- `Session Recorder/ContentView.swift` — app shell (Record/Sessions tabs, source sheet).
- `Session Recorder/Features/<FeatureName>/` — feature code (preferred for non-trivial features).
- `Session Recorder/MEMORY.md` — short session/project log.

## Feature folder pattern
Use a feature folder when a capability has multiple types or UI states:

```text
Session Recorder/Features/<FeatureName>/
  <FeatureName>Models.swift           (value types, UI/message state; no I/O)
  <FeatureName>Logic.swift            (pure/testable decisions; explicit inputs)
  <FeatureName>Service.swift          (Apple API/device/permission boundary)
  <FeatureName>Repository.swift       (local persistence; IDs only, no personal data unless approved)
  <FeatureName>ViewModel.swift        (coordinates service + logic + repository; UI state)
  <FeatureName>ViewModel+*.swift      (focused extensions when the view model grows)
  Views/
    <FeatureName>View.swift           (composition / entry view)
    <FeatureName>View+Previews.swift  (preview data and #Preview states)
    <SubView>.swift                   (focused subviews)
```

Not every feature needs every file. Keep it simple (Constitution C1). Current examples: `Features/AudioDevicesList/` (device and channel selection) and `Features/Recording/` (capture service, session file store, countdown, recording logic/settings, `RecordingViewModel` + `+Interruptions`, views and `RecordingCommands`) and `Features/SessionLibrary/` (library store, waveform/player/export services, library/detail/export view models, views and `SessionLibraryCommands`) `Features/FirstUse/` (access logic, first-use flag, Settings link, explanation and access notice) and `Features/Settings/` (settings models/logic, `app_settings_v1` repository, shared `AppSettingsStore`, theme applier, Settings view) and `Features/SessionsFolder/` (folder logic, `sessions_folder_bookmark_v1` bookmark repository, folder service for access/moves, shared `SessionsFolderStore`, Settings rows, library notice and iOS `FolderBrowserView` for Show in Files) and `Features/LiveActivity/` (shared attributes, pure logic, ActivityKit service, the one-time question; `RecordingViewModel+LiveActivity` drives it).

## Boundaries (Constitution C4)
- **Views** render state and emit user intent; they do not perform device discovery, permission I/O, persistence, or core selection rules.
- **Logic** is pure/deterministic where practical (explicit inputs, no I/O) so behavior is testable/verifiable.
- **Service** owns Apple API integration (AVFoundation/CoreAudio/MIDI as appropriate).
- **Repository** owns local persistence; persisted data must follow approved constraints (e.g., device/channel IDs only, no personal data).
- **View model** coordinates boundaries and exposes UI-ready state.

## File-split conventions
- Split large files by responsibility when scanning becomes difficult (e.g., `ViewModel+DeviceSelection.swift`, `ViewModel+ChannelSelection.swift`, `View+Previews.swift`).
- Prefer extensions/separate files over new abstractions. Avoid speculative protocols/types (C1).
- Keep previews in dedicated `*+Previews.swift` files when preview data is substantial (Constitution C5).
- When moving/renaming files or folders, update `AGENTS.md` and relevant `specs/<feature>/{plan,tasks}.md` to keep paths trustworthy (Constitution C2).

## Naming notes
- Use descriptive English names.
- Persistence components for local selection/config state may be named `Repository` (current convention) unless a different name is clearer; keep naming consistent within a feature.
- Spec/plan/task checkboxes should reflect the actual paths and names after refactors.
