# Tasks: Recording Countdown

Source: `specs/recording-countdown/spec.md`, `specs/recording-countdown/plan.md`.

- [x] **T1 — Setting** (RF-6): `countdownSeconds` with default, limits and tolerant decoding; field and stepper in Settings > Recording.
- [x] **T2 — Countdown state** (RF-1, RF-4, RF-5): checks at the tap and at the end, countdown, source lock, notices.
- [x] **T3 — Views** (RF-2, RF-3): digits, Cancel, Sessions indicator, menu, Esc and Space; previews.
- [x] **T4 — Spanish texts** (NFR-4).
- [x] **T5 — Unit tests**: setting rules, cancel, failed start, missing audio, disconnect and call.
- [ ] **T6 — Check on a real iPhone and Mac** (Completion Criteria):
  - Record counts 3, 2, 1 and starts; the file has nothing from before the start.
  - Lock the iPhone during the countdown: the recording starts.
  - Unplug the mixer during the countdown: notice, and nothing is recorded.
  - Settings: type 10, then 0; restart the app and check the value.
  - Mac: ⌘R and Esc cancel; Space does nothing.
