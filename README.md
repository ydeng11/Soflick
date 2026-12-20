# Soflick

<img src="design/branding/soflick-logo.png" width="128" alt="Soflick dark remote icon">

A native iPhone and Android remote for LG webOS TVs, built with SwiftUI and Jetpack Compose. Soflick connects directly to your TV over your home Wi-Fi, with no cloud account or backend.

[![Soflick product film: touchpad, volume, apps, inputs, typing in several languages and wake](design/ad/soflick-film-preview.webp)](https://imgur.com/a/KEsEu8y)

## Features

- Slide on the main touchpad to move the TV cursor and tap to click. In the TV browser, swipe up on the right-hand **Scroll** strip to read farther down the page, or swipe down to go back up. Tap the top, bottom, left or right edge of the touchpad for an arrow key, use OK to activate the focused item, or use Back and Home.
- Volume up/down, tap the speaker to mute or unmute, and one Play/Pause button, plus rewind and fast-forward. If the active TV app does not report its playback state, the button offers a choice of Play or Pause.
- Open the TV settings menu with the gear button.
- Wake a TV from standby by tapping a TV control.
- Search and launch installed apps; choose and reorder favorites for each TV.
- List and switch HDMI and other external inputs.
- Type into supported TV fields with the phone keyboard, including Simplified Chinese Pinyin.
- Control the TV by voice on iPhone through Siri and the Shortcuts app, without opening Soflick or unlocking the phone: "Turn on the TV with Soflick", "Open YouTube with Soflick", "Set the TV volume with Soflick".
- Tap the mic button on the remote and say a TV command in English or Mandarin with free wording and no app name: "open Jellyfin", "音量调到20", "切换到HDMI 2". Turning the TV off asks first.
- Dark interface and a matching graphite remote icon.

The keyboard opens when the TV reports a focused native text field. Committed edits stream to the TV; unfinished IME composition stays on the phone. Go / Return waits for pending edit acknowledgements, sends Enter once, and closes typing.

## Requirements

- iPhone running iOS 16 or later, or an Android phone running Android 8.0 or later.
- An LG webOS TV reachable on the same trusted local network.
- The TV's private IPv4 address and approval of its pairing prompt.
- To build the iPhone app, Xcode; the project has been built with Xcode 27.2. To build the Android app, see [Android development](docs/android.md).

## Install on Android

Soflick for Android is not on Google Play. Install the APK file directly:

1. On your phone, download `Soflick-<version>.apk` from the [Releases page](https://github.com/ydeng11/Soflick/releases).
2. Open the downloaded file. When Android asks, allow your browser or file manager to install unknown apps.
3. If Play Protect says that it does not recognize the developer, check that the file came from the Releases page, then choose to install it.
4. Open Soflick, tap the **Connection settings** button, enter your TV's address, connect, and approve pairing on the TV.

To update, install the newer APK over the old one. Your TV pairing and favorites are kept.

The Android app has been tested only on an Android 14 emulator with a simulated TV. It has not been tested with a physical TV.

## Build and run on iPhone

1. Open `WebOSRemote.xcodeproj` and select the `WebOSRemote` scheme.
2. Select your iPhone or an available iPhone simulator.
3. For a physical iPhone, choose your development team in Signing & Capabilities. Use your own bundle identifier for a separately signed app.
4. Build and run. The installed app is named **Soflick**.
5. Open Connection settings, enter your TV's address, connect, and approve pairing on the TV.

For Wake-on-LAN, enable **TV On With Mobile → Turn On via Wi-Fi** on a supported LG TV and connect once while it is on. Soflick saves the network adapter addresses reported by the TV. If the TV does not provide them, enter its MAC address in **Connection settings**. With the TV in standby, tap any TV control, including Apps, Inputs, Keyboard or the touchpad. Wait for **Connected to LG TV** before pressing the command you want. Opening Soflick, reconnecting, editing settings and dragging the touchpad leave the TV asleep. [LG setup guidance](https://www.lg.com/us/support/help-library/lg-tv-how-to-set-up-the-lg-thinq-app-on-your-lg-smart-tv--20152745625356)

The Xcode project, scheme and internal module retain the `WebOSRemote` name. No third-party app dependencies are required.

To explore the UI without a TV, add `--demo` under the scheme's Run arguments. Demo controls and typing produce local feedback without connecting to a TV.

## Tests

Run the platform-independent core tests on macOS:

```sh
swift test
```

Native app and demo UI tests are included in the Xcode scheme. See [simulator testing](docs/simulator-testing.md) for build and test commands and verification limits.

## Development

Verify TV-facing changes against the webOS simulator before testing on a physical TV. The simulator in `Tests/TVSimulator/` is a local-only harness (git-ignored). It serves a synthetic C5/webOS25 SSAP TV over TLS on your Mac and records a journal of what it received. Run it from the repository root with its Python environment, `.planning/build/webos-sim-venv`:

```sh
PY=.planning/build/webos-sim-venv/bin/python
HOST=$(ipconfig getifaddr en0)   # an address on this Mac, never the TV's

# Build the app, pair it with the simulated TV in a fresh iOS simulator, run the UI tests
$PY Tests/TVSimulator/run_ios_tv_integration.py --host $HOST --interactions
# Other modes: --preflight, --keyboard-e2e; narrow with --only-testing <XCTest selector>

# Or run the simulated TV alone and drive the app by hand
$PY Tests/TVSimulator/server.py --host $HOST
```

Evidence lands in `.planning/verification/<output name>/` (default `ios-tv-integration`). A run stops with "Existing file at -resultBundlePath" if that folder already holds a result, so pass a fresh `--output-name` for each run. Check the run's `journal.json` for the exact commands the TV received. A simulator pass proves UI, transport and modeled TV state, not real-TV compatibility. Confirm on the physical TV with the [device validation checklist](docs/device-validation.md).

## Compatibility and privacy

Soflick uses the TV's local SSAP WebSocket and pointer services. Pairing credentials and the TV certificate fingerprint are stored in device-only Keychain items on iPhone. On Android, they are encrypted with a key that stays in the Android Keystore, and they are excluded from backups. A changed TV certificate requires explicit approval and fresh pairing. Soflick reconnects to the saved TV when you open the app or return to it. It retries a dropped connection while you use the remote. Choosing **Disconnect** pauses automatic connections until you choose **Connect to TV**.

Text input depends on the TV app reporting a native editable field. Custom keyboards, including some YouTube search interfaces, may not support this flow. Siri commands need the TV paired once in the app; Android has no voice control yet. Automatic discovery and lock-screen controls are not implemented. Hardware behavior varies by TV, firmware and app; simulator results do not establish compatibility with every device.

See [connection and device validation](docs/device-validation.md) for setup, certificate handling and a hardware checklist. Legacy companion transport code remains in the core module, but the normal UI uses native TV input and does not require a TV helper app.

## Design and protocol references

The original Soflick icon was generated with an image-generation tool. [Design notes](design/branding/design-notes.md) and the [generation prompt](design/branding/generation-prompt.md) document the references and current dark design.

The remote protocol was cross-checked against LG's [ConnectSDK webOS service](https://github.com/ConnectSDK/Connect-SDK-iOS-Core/blob/master/Services/WebOSTVService.h) and [pointer input implementation](https://github.com/ConnectSDK/Connect-SDK-iOS-Core/blob/master/Services/Helpers/WebOSTVServiceMouse.m).

Soflick is an independent project and is not affiliated with or endorsed by LG Electronics. LG and webOS names identify compatible devices.
