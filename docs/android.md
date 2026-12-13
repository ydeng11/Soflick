# Android development

The Android app is in `android/`. It is a Kotlin and Jetpack Compose port of the iPhone app, with the same features and wording. The two apps share no code, so make each behavior change in both.

| Package | Ports | Contents |
| --- | --- | --- |
| `core` | `Sources/RemoteCore` | Protocol messages, address checks, wake packets, text-edit order. No Android UI. |
| `tv` | `Sources/WebOSRemote` models | Connection, pairing, certificate pinning, live typing, stored settings. |
| `ui` | `Sources/WebOSRemote` views | Compose screens, sheets and gestures. |

## Build and test

You need JDK 17 and an Android SDK with platform 34 and build tools 34.0.0. Set `JAVA_HOME` and `ANDROID_HOME`, then run these commands from `android/`:

```sh
./gradlew installDebug                # build and install on a connected emulator or phone
./gradlew testDebugUnitTest           # unit tests, no device needed
./gradlew connectedDebugAndroidTest   # UI tests on a running emulator; removes the app afterward
./gradlew lintDebug
```

To explore the UI without a TV, start the app in demo mode:

```sh
adb shell am start -n com.ihelio.soflick/.MainActivity --ez demo true
```

## Test against a simulated TV

On the emulator, `10.0.2.2` is the Mac that runs it. Soflick rejects a TV whose pointer socket is on a different address from the one entered, so the simulated TV must listen on the Mac's loopback address but report `10.0.2.2` as its pointer address. `Tests/TVSimulator/server.py` does not do this. The local-only wrapper `.planning/tools/android_tv.py` (git-ignored) does.

Start the wrapper on the Mac, then enter `10.0.2.2` in **Connection settings**. A pass proves the UI, the transport and the modeled TV state. It does not prove compatibility with a real TV.

## Build a release

Every update must be signed with the same key. Android refuses to install an update that has a different signature, so if the key is lost, users must uninstall Soflick and pair again.

1. Put the keystore and `signing.properties` in `android/signing/`. Git ignores this folder. The file needs `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. `storeFile` is relative to `android/signing/`.
2. In `android/app/build.gradle.kts`, increase `versionCode` by 1 and set `versionName`.
3. Run `./gradlew assembleRelease`.
4. Check the signature with `apksigner verify --print-certs app/build/outputs/apk/release/app-release.apk`. The SHA-256 certificate digest must be `1fd07dc0e6be279f7ec3dae2f43d5a6c58d6a5acfa70a78cc600a0955b03dccc`.
5. Attach the APK to a GitHub release as `Soflick-<version>.apk`.

Without `signing.properties`, the build produces an unsigned APK that Android does not install.
