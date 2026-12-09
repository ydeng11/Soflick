---
name: verify
description: Drive the Soflick iPhone remote (SwiftUI, LG webOS) in a throwaway iOS simulator and capture proof that a change works the way a user sees it. Use after changing anything under Sources/WebOSRemote or Sources/RemoteCore that affects the remote screen, Apps, Inputs, the keyboard bar or Connection settings, or whenever asked to run, screenshot or verify the app.
---

# Verify Soflick in the simulator

Soflick is an iPhone app. The user touches one screen (the remote) plus four sheets (Apps, Inputs, Connection settings, the keyboard bar). There is no server. Verification runs the real app in a simulator created for this run only.

**What this can prove.** `--demo` mode runs the real UI and view model but replaces every TV send with an on-screen notice `Demo: <command>` (from `LocalConnection.swift`). So a run proves which command a control sends, UI state, layout and persistence. It does NOT prove pairing, the SSAP/pointer sockets, Wake-on-LAN delivery or real-TV behavior. Those need the user's LG TV and the checklist in `docs/device-validation.md`. Never report TV compatibility from a simulator run.

All commands use the helper `.claude/skills/verify/scripts/soflick-verify` (call it `$V`), run from the repo root.

## Launch

```bash
V=.claude/skills/verify/scripts/soflick-verify
RUN=$($V up)              # default: launches with --demo
RUN=$($V up -tvReconnectPaused YES)   # or: non-demo, disconnected, no network attempts
```

`up` creates a new `iPhone 17` simulator on the newest iOS runtime (override with `SOFLICK_SIM_DEVICE_TYPE` / `SOFLICK_SIM_RUNTIME`), boots it, runs `xcodebuild build-for-testing` into `.verify/runs/<run>/DerivedData`, installs, launches, and prints the run id on stdout. Expect about 4 minutes cold. If the build fails, it prints the log tail and the log path. Run `down` before retrying.

Ready means the remote screen is usable, not just that the process exists. Take a screenshot (see Drive). In demo mode the header reads `Soflick` with status `Demo • no TV connection`, volume `12`, and favorites `YouTube AdFree`, `BiliTV`, `Wren`, `Nuvio`.

Relaunch with other arguments (terminates first; no arguments means `--demo`):

```bash
$V launch "$RUN" --demo
$V launch "$RUN" -tvHost 192.168.254.237 -wakeMAC.192.168.254.237 02:00:00:12:34:56 -tvReconnectPaused NO
```

Arguments starting with `-key value` set UserDefaults for that launch. Keys the app reads: `tvHost`, `tvReconnectPaused`, `wakeMAC.<host>`, `discoveredWakeMACs.<host>` (plist array, e.g. `("02:00:00:12:34:56")`), `favoriteApps.<host>` (`favoriteApps.demo` in demo mode).

## Doctor

Run first, and again whenever anything looks off:

```bash
$V doctor "$RUN"
```

It checks, read-only: the run's simulator exists and is Booted, Soflick is installed, the installed binary's SHA-256 matches this run's build, the process is running, and the build's git HEAD matches the current HEAD. It also prints the launch arguments. Any `FAIL` or a HEAD `WARN` means: do not trust what you drive. Run `$V launch "$RUN"` if only the process is down; otherwise `down` and `up`. After a `journey`, the process check can fail because XCUITest stops the app. Run `launch` before driving by hand.

Isolation: each run has its own simulator and build folder, so runs can go in parallel and never touch the user's own simulators. Never drive a simulator this run did not create. `$V list` shows runs that exist.

## Drive

Two harnesses, both on the run's simulator UDID (`cat .verify/runs/$RUN/udid`).

**1. Hand driving: the iOS Simulator tool** (`mcp__Claude_Code_iOS_Simulator__control`, pass `device: <UDID>`). Use `screenshot`, then `tap` / `swipe` / `touch_path` in device points (iPhone 17: 402×874; screenshot pixels ÷ 3). Use it to exercise a new or changed interaction the way a thumb does. Always screenshot before choosing coordinates. The `Demo: …` notice line appears under the status after the first action and pushes everything below it down about 35 pt.

**2. Scripted journeys: the existing XCUITests** in `UITests/RemoteUITests.swift`, which address controls by accessibility label/identifier:

```bash
$V journey "$RUN" testMediaAndSettingsKeysReachTheTV [moreTestNames...]
```

It runs `test-without-building` with `-only-testing` against the run's simulator and writes an `.xcresult` plus a log into the evidence folder. Exit code = test result. A new behavior with no matching test needs a new test in `RemoteUITests` (TDD per AGENTS.md), then `down`/`up` to rebuild, because `journey` reuses the run's build.

Stable handles (labels unless noted): `Turn off TV`/`Turn on TV`, `Connection settings`, `Cursor touchpad`, `TV page scroll strip`, `Back`, `OK`, `Home`, `TV settings`, `Keyboard`, `Apps`, `Inputs`, `Rewind`, `Play/Pause`, `Fast forward`, `Volume` (value: level, `Muted` or `Receiver`), then in its panel `Mute`/`Unmute`, `Volume up`/`Volume down` (receiver only), `Close volume`, `Edit favorites`; identifiers `notice`, `volumeSlider` (TV speakers only), `shortcut-<appId>`, `choose-<appId>`, `launch-<appId>`, `favorite-<appId>`, `input-<inputId>`, `tvKeyboardPanel`, `liveKeyboardStatus`; text fields `Text composer`, `TV IP address`, `TV MAC address`.

Feature recipes live in [features/README.md](features/README.md). If you claim a feature works, cover every entry point its file lists, or name the ones you skipped.

## Evidence

Everything goes to `.verify/evidence/<run>/` (gitignored). `down` keeps this folder.

```bash
$V shot "$RUN" <name>       # PNG of the simulator screen; prints its path
```

Proof standards:
- Use the real user path: taps on the real controls, or XCUITest queries by label. No calling view-model methods, no test-only hooks.
- Capture the action and its result. Take a screenshot before, do the action, then take a screenshot showing the `Demo: <command>` notice and changed state (volume level, favorite order, open sheet).
- For persistence (favorites order, saved MAC), prove it after `$V launch "$RUN"` relaunches the app, not just in the same session.
- `--demo` is the only stub, and it sits at the TV boundary. Say so in the report and don't claim the TV received anything.
- Report the run id, the git HEAD from doctor, the feature file and entry points covered, and the artifact paths.

## Cleanup

```bash
$V down "$RUN"
```

Shuts down and deletes only the simulator recorded for this run, and removes `.verify/runs/<run>` (build and state). Evidence in `.verify/evidence/<run>/` stays. Never kill Simulator or `xcodebuild` by name. Run `down` after a failed `up` too. Remove old evidence folders by hand only when the user asks.

## Helpers

`scripts/soflick-verify` is the only helper. Subcommands: `up [launch args]`, `doctor <run>`, `launch <run> [args]`, `shot <run> <name>`, `journey <run> <test...>`, `down <run>`, `list`. Running it without a subcommand prints usage.
