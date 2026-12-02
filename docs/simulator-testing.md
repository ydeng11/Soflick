# Simulator testing

The repository includes a Swift package for core protocol/model tests, native hosted app tests and demo UI tests. No physical TV is required for these suites.

## Core tests

```sh
swift test
```

These cover private-network endpoints, pointer destination validation, registration, app/input catalogs, favorites, committed Unicode text and legacy companion transport behavior.

## Build the app

```sh
xcodebuild -project WebOSRemote.xcodeproj -scheme WebOSRemote \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## Native and UI tests

List available iPhone simulators:

```sh
xcrun simctl list devices available
```

Replace `<SIMULATOR_UDID>` with an available iPhone simulator identifier:

```sh
xcodebuild -project WebOSRemote.xcodeproj -scheme WebOSRemote \
  -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' \
  -parallel-testing-enabled NO test
```

The shared scheme includes `AppTests` and `RemoteUITests`. Native tests cover certificate trust, favorites, keyboard sessions, composition and Go ordering. The branding test checks the chosen display name, original app identity and compiled primary icon. If you change the bundle identifier to sign your own copy, update that identity expectation accordingly. Demo UI tests exercise navigation, favorites and the compact keyboard without sending TV commands.

To compile the test targets without running a simulator:

```sh
xcodebuild -project WebOSRemote.xcodeproj -scheme WebOSRemote \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

## Verification scope

For the initial public source snapshot, 25 core tests passed with no failures or skips. The app and native/UI test targets compiled successfully, and the final dark icon was compiled into the app. The latest branding-stage simulator runs could not execute because Xcode simulator discovery failed; those attempts are not counted as passing tests.

These tests verify client logic and offline behavior. They do not establish physical-TV pairing, app playback or custom-keyboard compatibility. Use the [device validation checklist](device-validation.md) for those checks. Local synthetic-TV harnesses, device-install records and research archives are not part of this public source snapshot.
