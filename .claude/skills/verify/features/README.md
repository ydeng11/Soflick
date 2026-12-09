# Soflick verification map

This folder is the maintained list of what to check in Soflick. Read this index before driving the app, then use the matching feature file as the recipe. `$V` is `.claude/skills/verify/scripts/soflick-verify` and `$RUN` is the run id from `$V up`.

## Baseline preconditions

- A run created by `$V up` (fresh simulator, `--demo`), with `$V doctor "$RUN"` all `ok`.
- Demo baseline: status `Demo • no TV connection`, volume `12` unmuted, playback "playing", favorites `YouTube AdFree`, `BiliTV`, `Wren`, `Nuvio`, inputs `HDMI 1` (connected) and `HDMI 2` (disconnected).
- Never drive a simulator this run did not create.

## Driving conventions

- Start each recipe from a fresh launch: `$V launch "$RUN"`.
- Hand driving uses the iOS Simulator tool with `device: <UDID>`; scripted driving uses `$V journey "$RUN" <test>`. Each recipe names both where a test exists.
- Find controls by the accessibility labels and identifiers listed in each file. Take a screenshot before using coordinates. The `Demo:` notice line shifts the layout down about 35 pt after the first action.
- Demo mode stands in for the TV. The proof of "sent X to the TV" is the notice `Demo: X`, nothing more.

## Proof and skip reporting

- Take a screenshot before and after each action (`$V shot "$RUN" <feature>-<step>`). The after shot shows the notice or changed state.
- Persistence proof needs a relaunch (`$V launch "$RUN"`) and a second screenshot.
- Report every entry point you skipped, and why. Don't count a journey as proof for an entry point it does not tap.
- Real-TV behavior (pairing, sockets, wake, playback state) is out of reach here. Report it as unverified and point to `docs/device-validation.md`.

## Feature entry contract

Each file has an H1, one paragraph, then exactly: `Sub-features`, `How to get to it (user POV)`, `Driving it with soflick-verify`, `Gotchas`.

## Features

- [Remote keys](./remote-keys.md): Back, OK, Home, TV settings, Rewind, Fast forward, touchpad edge arrows.
- [Touchpad and scroll strip](./touchpad.md): cursor move, click, page scroll.
- [Volume, playback and power](./volume-playback-power.md): volume steps, mute, Play/Pause, power off and wake.
- [Apps and favorites](./apps-favorites.md): launch from favorites or the Apps sheet, choose and reorder favorites.
- [TV keyboard](./keyboard.md): compact typing bar, composer, Go.
- [Inputs](./inputs.md): list and switch external inputs.
- [Connection settings](./connection-settings.md): disconnected state, TV address, MAC override and help, wake on tap.
