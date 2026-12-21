# Changelog

Soflick records notable changes here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Changes up to 0.1.1 are in the git history only.

## [Unreleased] on `dev`

The `dev` branch merges three open pull requests on top of `main` at 0.1.1. The pull requests stay open until they merge into `main`.

### Added

- iPhone: control the TV from Siri and the Shortcuts app without opening Soflick ([#3](https://github.com/ydeng11/Soflick/pull/3)). Phrases name Soflick, for example "Open YouTube with Soflick" or "Open Jellyfin via Soflick". Supported commands are power on (Wake-on-LAN) and off, volume and mute, play and pause, open an app, and switch input. Turning the TV off asks first. Siri commands need the TV paired once in the app.
- iPhone: a mic button on the remote ([#4](https://github.com/ydeng11/Soflick/pull/4)). Say a TV command in English or Mandarin without saying "Soflick", for example "open Jellyfin", "音量调到20" or "切换到HDMI 2". The listening card shows the words live, has an English and 中文 switch, and remembers the language.

### Fixed

- Developer tooling: the verify skill's `doctor` no longer reports a running app as `FAIL` ([#5](https://github.com/ydeng11/Soflick/pull/5)). Under `pipefail`, `grep -q` closed the pipe early and failed the check. This does not change the app.

### Status

Verified:

- `swift test` passes on `dev`, and the app's unit tests passed on the voice branch.
- A local fake webOS TV accepted the voice commands, 5 of 5 tests.
- In the iOS simulator, in demo mode, the mic opens the listening card. The Microphone and Speech Recognition prompts show Soflick's text, and the card stays open through them. **Don't Allow** closes the card with the Settings notice.
- The fixed `doctor` passed 6 of 6 runs with the app running, failed after the app was stopped, and failed with the simulator shut down.

Not verified yet:

- Any of this on a real LG TV. A simulator pass does not prove real-TV compatibility.
- The iPhone mic checks in `docs/device-validation.md` ("Mic button", steps 1 to 7). The test Mac has no microphone, so recognition, **Done**, the language switch and its saved value, and tap-outside cancel never ran.
- That "Open Jellyfin via Soflick" now opens Jellyfin on the iPhone. Before the fix in #3, Siri sent that phrase to the App Store.
- Wake-on-LAN started from voice.

Known gaps:

- Android has no voice control yet.
- The verify helper's process check also matches the UI test runner's name, so a leftover runner could pass the check while the app is down. With the simulator shut down, `doctor` stops after two checks.
