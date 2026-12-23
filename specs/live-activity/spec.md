# Spec: Live Activity

**Status:** approved 2026-12-23; the real-device checks are pending (Known Risk).

## Context and Goal
Session Recorder is used for long DJ sets: the user presses Record and does not touch the phone until Stop. Levels are read on the mixer; the phone only confirms that the recording is running and does not clip. Today that needs the app open on screen. This feature shows the recording as a Live Activity on the Lock Screen and in the Dynamic Island, so a glance is enough while the phone is locked or another app is open.

## Users
- DJs/musicians recording a long session on iPhone or iPad with the device locked or another app open.

## User Stories
- As a user, I want to see on the Lock Screen that my session is still recording and for how long, without unlocking.
- As a user, I want to see whether the recording has clipped, so I can lower the gain on the mixer.
- As a user, I want to notice when the recording was paused or stopped by itself.
- As a user, I want to tap it and land on the recording.

## Functional Requirements

### RF-1: When it exists
- When a recording starts on iPhone/iPad (recording RF-3) and the user turned the option on (RF-8), the system shall start one Live Activity for it. It exists while the recording is active or paused.
- A countdown before recording (separate feature) shall not start it; it starts with the recording itself.
- If iOS does not allow it at that moment (for example, the app is no longer in the foreground), the system shall try again the next time the app is in the foreground with a recording in progress.
- If Live Activities are turned off for the app in iOS Settings, or the start fails, the recording shall work exactly as today, with no error message.
- Removing the Live Activity from the Lock Screen shall not affect the recording, and it shall not come back during that recording.

### RF-2: Content
- It shall show:
  - the state: `REC` or `PAUSED`, with the same colors and icons as the app;
  - the **elapsed time** (`H:MM:SS`), running by itself while recording and frozen while paused; paused time is not counted (recording RF-4);
  - whether the recording has **clipped** (RF-3);
  - when it paused by itself, a short reason: device disconnected, call or another app, or no audio.
- It shall not show the session name, file size, remaining time or level meters.
- **Lock Screen:** all of the above.
- **Dynamic Island, compact:** state icon on one side and elapsed time on the other. While recording, the icon becomes a warning triangle once it has clipped; while paused, the pause icon is always shown.
- **Dynamic Island, minimal and limited width:** the state icon only, same rule.
- **Dynamic Island, expanded:** same information as the Lock Screen.

### RF-3: Clipping
- From the first clip until the recording ends, it shall show `CLIP` with the elapsed time of the most recent clip (for example, `CLIP 1:12:04`).
- Continuous clipping shall not produce continuous updates: the shown time is refreshed at most about every 15 seconds.
- The meters and the `CLIP` indicator in the app do not change (recording RF-2).

### RF-4: Problems during the recording
- When the recording pauses by itself (recording RF-8), the content shall change to `PAUSED` with the reason.
- The change shall also light up the screen, without sound. Pauses made by the user, resumes and clips shall not.

### RF-5: End
- When the user stops the recording, the Live Activity shall disappear at once: the app already shows the saved notice.
- When the recording stops by itself (time limit, storage full, audio error), it shall change to a final "Recording stopped" state with the reason and the final elapsed time, and stay on the Lock Screen for up to 30 minutes or until the user opens the app.
- When the user closes the app during a recording, the Live Activity shall disappear at once. The recording ends there and is saved on the next launch (recording RF-8).
- If the app ends without warning (crash, or iOS terminates it), iOS gives no chance to remove it: it stays until the next launch or the 8-hour limit.
- When the app starts and no recording is in progress (for example, after a crash), it shall remove any Live Activity left behind.

### RF-6: Tap
- Tapping it anywhere shall open the app on the Record tab.
- There are no buttons (no Stop, no Pause) in this version.

### RF-7: Recordings longer than 8 hours
- iOS ends every Live Activity after 8 hours; the recording shall continue unaffected.
- When the app comes to the foreground during a recording, the system shall replace an ended or old Live Activity with a new one, which starts a new 8-hour period. The elapsed time continues from the real value.
- iOS can keep the ended one on the Lock Screen for up to 4 more hours. It shall then say that it is no longer updated and to open the app, instead of still showing `REC`.

### RF-8: Turning it on and off
- Settings › Recording shall have a **Live Activity** option (iPhone/iPad only). It is off until the user turns it on. Changing it during a recording applies at once.
- The first time the app can record (audio input allowed, after the first-use explanation), the system shall ask once, with a system alert, whether to turn it on: **Turn On** / **Not Now**. Users who already had the app are asked once too, the next time they open it.
- It shall not ask during a recording, or while Live Activities are turned off for the app in iOS Settings.
- When the option is on but iOS Settings does not allow it, the option shall say so and offer **Open Settings**.
- The choice is saved with the other settings on the device.

## Non-Functional Requirements
- **NFR-1:** It never delays, pauses or fails a recording, and never affects the recorded audio.
- **NFR-2:** It is updated only when its content changes (state, reason, clip), never every second.
- **NFR-3:** All data stays on the device: no push notifications, no backend.
- **NFR-4:** Texts in English and Spanish; VoiceOver reads the state, elapsed time and clipping as one sentence; readable on Always-On displays and in StandBy.
- **NFR-5:** Only Apple frameworks. The Mac app builds and behaves as before.

## Edge Cases
- Pause and resume several times: the elapsed time matches the app each time (RF-2).
- Phone locked right after pressing Record: the recording runs; the Live Activity appears then or the next time the app is opened (RF-1).
- Several windows on iPad: still one Live Activity (RF-1).
- Device reconnects while paused: stays `PAUSED`, because the recording does not resume by itself (recording RF-8).
- Recording resumes by itself after a call: back to `REC` and the reason disappears (RF-2).
- Storage warning at 10/30/60 minutes: not shown here in this version.
- iPhone paired with a Mac or Apple Watch: iOS may show it there too with its default look; no custom layout.

## Known Risk
- Developers have reported iOS refusing Live Activity updates from apps that **play** audio in the background, with other reports of it working since iOS 18.3. We found nothing conclusive for apps that **record**. The elapsed time runs without updates, but `PAUSED` and `CLIP` need them. This must be checked on a real, locked iPhone before merging; the Simulator is not a valid test. If updates are refused, the scope goes back to Jhamir.

## Out of Scope
- Stop, Pause or any other button; starting a recording from the Lock Screen, Control Center or Siri.
- Home Screen widgets, custom Apple Watch or CarPlay layouts, a Live Activity on Mac.
- Level meters.

## Completion Criteria
- With the iPhone locked, the Lock Screen and Dynamic Island show `REC` and an elapsed time equal to the app's (RF-1, RF-2).
- Clipping, a user pause, a disconnect and a call are reflected while the phone stays locked (RF-2–RF-4).
- User stop removes it; a time-limit stop leaves the final state (RF-5).
- Tapping opens the Record tab from the Sessions tab and from another app (RF-6).
- With Live Activities off in iOS Settings, or the option off, recording works as before (RF-1, RF-8).
- The question appears once, for new and existing users, and the option in Settings follows the answer (RF-8).
- A recording longer than 8 hours is complete, and opening the app brings the Live Activity back (RF-7).
- macOS build and unit tests pass (NFR-5).

## Decisions
- **2026-12-23 (Jhamir):** build it as a new feature with state, elapsed time and clipping on the Lock Screen and Dynamic Island; tapping opens the app; no Stop button in the first version.
- **2026-12-23 (Jhamir), clipping:** `CLIP` stays with the time of the last clip until the recording ends.
- **2026-12-23 (Jhamir), automatic pause:** light up the screen without sound. A sound could be sent to the mixer, because iOS can use the connected USB-C device as the audio output.
- **2026-12-23 (Jhamir):** an option in Settings, and a question the first time the user enters, so that users turn it on themselves. The question is an alert, because the first-use explanation already fills the screen.

## Open Questions
- None.
