# Plan: Recording Countdown

## References
- `docs/constitution.md` (C1–C6)
- `specs/recording-countdown/spec.md` (RF-1–RF-6, NFR-1–NFR-4)
- `specs/recording/spec.md` (RF-3, RF-4, RF-7–RF-9), `specs/settings/spec.md` (RF-1)

## 1) Files
No new app files: the countdown is one more state of the recorder. Paths are relative to `Session Recorder/Features/`.

| File | Change | RF |
|---|---|---|
| `Recording/RecordingModels.swift` | State `countdown(secondsLeft:)`; notices for a disconnect or call during the countdown | RF-1, RF-4 |
| `Recording/RecordingLogic.swift` | Cancel delay, VoiceOver text | RF-3, NFR-3 |
| `Recording/ViewModels/RecordingViewModel.swift` | Start checks, countdown task, cancel, source lock | RF-1, RF-3–RF-5 |
| `Recording/ViewModels/RecordingViewModel+Interruptions.swift` | Disconnect, call or capture failure cancels the countdown | RF-4 |
| `Recording/Views/` (controls, status, indicator, commands), `ContentView.swift` | Digits, Cancel, menu, Esc, Space | RF-2, RF-3 |
| `Settings/` (models, logic, view) | `countdownSeconds` in `app_settings_v1`; number field with stepper | RF-6 |

## 2) Technical design
- `RecordingState.hasActiveRecording` is also true during the countdown, so the source lock, blocked playback and the Sessions indicator apply without extra rules. No file exists until the countdown ends.
- The start checks run at the tap and again at the end. The file is created at the end, so its name has the real start time.
- Capture (the meters) keeps running during the countdown. On iOS this is what keeps the app alive when the device is locked, and lets the recording start in the background.
- Each second is timed against the start of the countdown, so delays do not add up.
- The "no audio" check starts at the tap and is not restarted when the recording begins.
- `countdownSeconds` is an added field: settings saved by earlier versions get the default, and the key is unchanged.
