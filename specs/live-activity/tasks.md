# Tasks: Live Activity

Source: `specs/live-activity/spec.md`, `specs/live-activity/plan.md`.

- [x] **T1 — Shared attributes and logic, with unit tests** (RF-1–RF-3, RF-7, RF-8)
- [x] **T2 — Widget extension target and views** (RF-2, RF-6)
- [x] **T3 — Service and recording connection** (RF-1, RF-3–RF-5, RF-7)
- [x] **T4 — Option in Settings and one-time question** (RF-8)
- [x] **T5 — English and Spanish texts, docs** (NFR-4, C2)
- [x] **T6 — CI passes** (macOS build, unit tests)
- [ ] **T7 — Real iPhone** (before merging)
  - First: record, lock, wait more than 1 minute, then clip and unplug the mixer. `CLIP` and `PAUSED` must appear while locked. If they do not, stop and review the scope.
  - The alert lights up the screen without any sound, also through the mixer.
  - Elapsed time equals the app's after several pauses and after 1 hour.
  - Stop removes it; a time-limit stop leaves the final state.
  - Closing the app from the app switcher during a recording removes it.
  - Tap opens the Record tab from the Sessions tab.
  - The question appears once; the option works during a recording; option on with Live Activities off in iOS Settings.
  - Longer than 8 hours: the old one says it is no longer updated and opening the app brings it back.
