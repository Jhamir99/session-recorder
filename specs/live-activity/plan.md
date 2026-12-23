# Plan: Live Activity

## References
- `docs/constitution.md` (C1–C6), `specs/live-activity/spec.md`, `specs/recording/spec.md` (RF-3–RF-8), `specs/first-use/spec.md`

## 1) Files
| File | Action | Responsibility | RF |
|---|---|---|---|
| `Features/LiveActivity/RecordingActivityAttributes.swift` | Create | Data shared by the app and the extension | RF-2 |
| `Features/LiveActivity/RecordingActivityLogic.swift` | Create | Pure rules: content, clip update rate, renewal, when to ask | RF-1–RF-3, RF-7, RF-8 |
| `Features/LiveActivity/RecordingActivityService.swift` | Create | ActivityKit boundary: start, update, end, renew, remove | RF-1, RF-4, RF-5, RF-7 |
| `Features/LiveActivity/Silence.wav` | Create | Alert without an audible sound | RF-4 |
| `Features/LiveActivity/Views/LiveActivityOfferView.swift` | Create | One-time question | RF-8 |
| `Features/Recording/ViewModels/RecordingViewModel+LiveActivity.swift` | Create | Connects recording changes to the service (no-op on Mac) | RF-1–RF-5 |
| `Session RecorderWidgets/` | Create | Extension: Lock Screen and Dynamic Island views, texts | RF-2, RF-6 |
| `RecordingViewModel.swift`, `+Interruptions.swift` | Modify | Calls at start, pause, resume, stop, clip and app activation | RF-1–RF-5 |
| `ContentView.swift`, `SettingsView.swift`, `AppSettingsModels.swift` | Modify | Tap opens Record; question; option | RF-6, RF-8 |

## 2) Technical decisions
| Decision | Rejected alternative |
|---|---|
| Elapsed time is a system timer started at `now − recorded time`; paused with `pauseTime`. | An update per second: throttled by iOS and uses battery. |
| `liveActivity: Bool?` in `app_settings_v1`; nil means not asked yet. | A separate "already asked" flag: two values that could disagree. |
| Content becomes stale 5 minutes before the 8-hour limit, so what stays on the Lock Screen no longer says `REC`. | Stale at 8 h: the system may already have ended it. |
| Opening the app replaces a Live Activity older than 1 hour. | Only when it has ended: it would end again soon after opening. |
| ActivityKit calls are queued one after another. | Independent tasks: an older update could win. |
| Silent sound file for the alert: ActivityKit has no "no sound" option. | Default sound: could reach the mixer. |

## 3) Verification
- CI: macOS build, iOS Simulator build and unit tests of the logic.
- Real iPhone, locked (the Simulator does not reproduce the background restrictions): see T7 in `tasks.md`.
