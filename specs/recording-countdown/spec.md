# Spec: Recording Countdown

## Context and Goal
Today recording starts as soon as the user taps **Record** (recording RF-3). This feature adds a short countdown between the tap and the start of the recording, so the user has time to put the phone down and get their hands back on the mixer. It is 3 seconds by default, and the user can set another number of seconds, or turn it off, in Settings.

Typical use is a long DJ set: tap Record, do not touch the device until the end, tap Stop. After the tap nobody may be looking at the screen, so a countdown must never end with nothing being recorded and no explanation.

## Users
- DJs/musicians who start a recording and then need a moment before they play.

## User Stories
- As a user, I want a few seconds between tapping Record and the start of the recording, so the beginning does not contain me handling the phone.
- As a user, I want to choose how many seconds, or no countdown at all.
- As a user, I want to cancel if I tapped Record by mistake, without leaving a session behind.
- As a user, I want to know right away if the recording will not be able to start.

## Functional Requirements

### RF-1: Countdown before recording
- When the user starts a recording (record button, Recording menu or ⌘R) and the countdown is on, the system shall count down the chosen number of seconds and then start the recording by itself.
- During the countdown nothing shall be written to storage. The countdown is not part of the recording, its elapsed time or the time limit (settings RF-8).
- The session name shall use the date and time when the recording really starts, not the time of the tap (recording RF-6).
- When the countdown is off, recording shall start immediately, as today.
- **Resume** shall never count down.

### RF-2: What the user sees
- During the countdown, the Record tab shall show the remaining whole seconds in large digits (`3`, `2`, `1`) with the text "Recording starts in", in the place where `REC` and the elapsed time appear afterwards. `REC` shall not be shown until the recording has started.
- The level meters shall stay visible.
- In place of the record button, the system shall show **Cancel**.
- On the Sessions tab, the recording indicator (recording RF-4) shall show the countdown, and tapping it shall return to the Record tab.
- The app shall play no sounds during the countdown: the built-in microphone could record them.

### RF-3: Cancel
- When the user cancels, the system shall return to idle at once, without a file, a session or a notice.
- On Mac, and on iPad with a keyboard, ⌘R (shown as **Cancel Countdown** in the Recording menu) shall cancel; Esc shall also cancel on the Record tab. Space shall do nothing during the countdown.

### RF-4: Problems are reported before the countdown ends
- When the user taps Record, the system shall make the existing start checks first (permission, valid source, device available, at least 1 minute of free storage; recording RF-3). If one fails, it shall show the existing error at once and shall not count down.
- If the device disconnects or a call or another app takes the audio input during the countdown, the system shall cancel the countdown and show a notice saying that the recording did not start and why. It shall not start with a different device.
- The "no audio is arriving" check (recording RF-3) shall count from the tap, so the countdown seconds are included and the problem is reported as early as possible.
- Storage shall be checked again when the countdown ends.

### RF-5: Locked while counting down
- During the countdown the source and quality shall be locked and library playback shall be unavailable, as during a recording (recording RF-4).
- If the user locks the device, switches to another app or closes the window, the countdown shall continue and the recording shall start (recording RF-7).
- "Keep screen on while recording" (settings RF-5) shall also apply during the countdown.
- All windows shall show and control the same countdown.

### RF-6: Setting
- Settings > Recording shall contain **Countdown before recording**, with a short hint, where the user can enter any whole number of seconds from **0 to 60**. With 0 the hint says that the countdown is **off**.
- Default: **3 seconds**, also for people who already use the app.
- A number above 60 becomes 60. If the field is left empty, the last valid value is kept.
- The value shall be saved on the device with the other settings. A change made during a countdown applies from the next recording.

## Non-Functional Requirements
- **NFR-1:** Works on iPhone, iPad and Mac; the digits and Cancel stay visible in small windows and at large Dynamic Type sizes.
- **NFR-2:** The recording starts within about 0.5 seconds of the end of the countdown, with no audio lost after `REC` appears.
- **NFR-3:** VoiceOver announces the countdown once when it starts ("Recording starts in 3 seconds") and not every second, so speech is not picked up by the microphone when recording begins.
- **NFR-4:** All texts have a Spanish translation.

## Edge Cases
- Record tapped twice quickly: the second tap does not start another countdown (RF-1). It must not cancel the first one by accident either, so Cancel ignores taps for a brief moment after it appears.
- Cancel tapped as the countdown reaches zero: either it is cancelled and there is no file, or the recording has started and Stop is shown; never both (RF-3).
- Device unplugged at second 1 and the app falls back to the built-in microphone: the countdown is cancelled; the built-in microphone is not recorded by surprise (RF-4).
- Free storage drops below 1 minute during the countdown: the existing error is shown and no file is left (RF-4).
- App terminated during the countdown: there is nothing to recover (RF-1).
- Settings saved by an earlier version: they are kept, and the countdown is 3 seconds (RF-6).

## Out of Scope
- Countdown before Resume.
- Sounds, vibration or a metronome count-in.
- Starting automatically when sound is detected, and scheduled recordings.
- Showing the countdown in the Live Activity (separate feature): it starts when the recording starts.

## Completion Criteria
- With the default setting, Record counts 3, 2, 1 and starts by itself; the file contains nothing from before the start (RF-1, RF-2).
- 0 starts immediately; other values from 1 to 60 are respected and remembered after a restart (RF-6).
- Cancel leaves no file and no session (RF-3).
- Missing permission, no source or no storage is reported at the tap; a disconnect or call during the countdown cancels it with a notice (RF-4).
- Locking the iPhone during the countdown still produces a recording (RF-5).
- Unit tests cover the countdown rules and the setting; checked on a real iPhone and Mac.

## Changes to Other Specs
- `specs/recording/spec.md`: RF-3 (start), RF-4 (state UI) and RF-9 (menu and shortcuts) refer to this feature.
- `specs/settings/spec.md`: the new option in the Recording section.

## Decisions (approved 2026-12-23)
- **Buttons during the countdown:** only **Cancel**; no "Start Now".
- **Range:** 0 to 60 seconds, 3 by default.

## Open Questions
- None.
