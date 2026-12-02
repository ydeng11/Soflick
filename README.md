# Soflick

<img src="design/branding/soflick-logo.png" width="128" alt="Soflick dark remote icon">

A native iPhone remote for LG webOS TVs, built with SwiftUI. Soflick connects directly to your TV over your home Wi-Fi, with no cloud account or backend.

## Features

- Swipe navigation and directional buttons, focused-item OK, Back and Home.
- Volume, mute, and separate Play and Pause controls.
- Search and launch installed apps; choose and reorder favorites for each TV.
- List and switch HDMI and other external inputs.
- Type into supported TV fields with the iPhone keyboard, including Simplified Chinese Pinyin.
- Dark interface and a matching graphite remote icon.

The keyboard opens when the TV reports a focused native text field. Committed edits stream to the TV; unfinished IME composition stays on the phone. Go / Return waits for pending edit acknowledgements, sends Enter once, and closes typing.

## Requirements

- iPhone running iOS 16 or later.
- An LG webOS TV reachable on the same trusted local network.
- The TV's private IPv4 address and approval of its pairing prompt.
- Xcode for building and signing; the project has been built with Xcode 27.2.

## Build and run

1. Open `WebOSRemote.xcodeproj` and select the `WebOSRemote` scheme.
2. Select your iPhone or an available iPhone simulator.
3. For a physical iPhone, choose your development team in Signing & Capabilities. Use your own bundle identifier for a separately signed app.
4. Build and run. The installed app is named **Soflick**.
5. Open Connection settings, enter your TV's address, connect, and approve pairing on the TV.

The Xcode project, scheme and internal module retain the `WebOSRemote` name. No third-party app dependencies are required.

To explore the UI without a TV, add `--demo` under the scheme's Run arguments. Demo controls and typing produce local feedback without connecting to a TV.

## Tests

Run the platform-independent core tests on macOS:

```sh
swift test
```

Native app and demo UI tests are included in the Xcode scheme. See [simulator testing](docs/simulator-testing.md) for build and test commands and verification limits.

## Compatibility and privacy

Soflick uses the TV's local SSAP WebSocket and pointer services. Pairing credentials and the TV certificate fingerprint are stored in device-only Keychain items. A changed TV certificate requires explicit approval and fresh pairing. The app disconnects when it enters the background.

Text input depends on the TV app reporting a native editable field. Custom keyboards, including some YouTube search interfaces, may not support this flow. Automatic discovery, waking a powered-off TV, Siri integration and lock-screen controls are not implemented. Hardware behavior varies by TV, firmware and app; simulator results do not establish compatibility with every device.

See [connection and device validation](docs/device-validation.md) for setup, certificate handling and a hardware checklist. Legacy companion transport code remains in the core module, but the normal UI uses native TV input and does not require a TV helper app.

## Design and protocol references

The original Soflick icon was generated with an image-generation tool. [Design notes](design/branding/design-notes.md) and the [generation prompt](design/branding/generation-prompt.md) document the references and current dark design.

The remote protocol was cross-checked against LG's [ConnectSDK webOS service](https://github.com/ConnectSDK/Connect-SDK-iOS-Core/blob/master/Services/WebOSTVService.h) and [pointer input implementation](https://github.com/ConnectSDK/Connect-SDK-iOS-Core/blob/master/Services/Helpers/WebOSTVServiceMouse.m).

Soflick is an independent project and is not affiliated with or endorsed by LG Electronics. LG and webOS names identify compatible devices.
