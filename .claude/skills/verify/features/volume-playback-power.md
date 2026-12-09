# Volume, playback and power

Volume is one button, `Volume`, at the end of the media row after Rewind, Play/Pause and Fast forward. It shows the speaker and, for TV speakers, the level (its accessibility value is the level, `Muted`, or `Receiver`). Tapping it opens a panel pinned above the button over a dimmed screen; tapping outside (`Close volume`) closes it. The panel depends on where sound goes:

- **TV speakers** (the TV reports a level): a tall bar, `volumeSlider`, that sets an exact level with `audio/setVolume` (coalesced, one request per 120 ms), the level under it, and `Mute`/`Unmute`.
- **Receiver or soundbar** (`soundOutput` not a TV speaker, or `adjustVolume` false): no level and no slider, because a receiver moves a different amount per step depending on pace. Instead `Volume up`/`Volume down` send `audio/volumeUp`/`audio/volumeDown` (reaching the receiver over HDMI-CEC); a tap is one step, holding repeats a step every 0.2 s after 0.4 s until release. Then `Mute`/`Unmute`.

A single Play/Pause button toggles playback. Power asks before turning a connected TV off, and wakes a sleeping one with Wake-on-LAN.

## Sub-features

- `vol-button` `Volume` sits in the media row and shows the level or `Muted`.
- `vol-slider` TV speakers: dragging `volumeSlider` sets the level (`Demo: Volume N`). The panel stays put if a notice appears mid-drag.
- `vol-steps` receiver: `Volume up`/`Volume down` step once per tap; holding keeps stepping and stops on release. Demo notice `Demo: VOLUMEUP • receiver N`.
- `vol-mute` `Mute`/`Unmute` in the panel; the `Volume` value reads `Muted`.
- `play-toggle` `Play/Pause` alternates `Pause` and `Play`.
- `power-confirm` `Turn off TV` asks; `Cancel` sends nothing, `Turn Off` sends power off.
- `power-wake` with the TV not connected and a wake address saved, the button reads `Turn on TV` and sends Wake-on-LAN without asking.

## How to get to it (user POV)

- The speaker button at the end of the media row, then the panel above it.
- The Play/Pause button of the media row.
- The power button at the top right of the header.

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch (volume `12`, unmuted, playing); `$V doctor "$RUN"` all `ok`.
- For the receiver panel, launch with `--demo -demoSoundOutput external_arc` (demo receiver starts at 38).

- **Slider and mute.** Tap `Volume`, drag the bar, tap `Mute`, `Unmute`, `Close volume`. Scripted: `$V journey "$RUN" testVolumeButtonOpensAnExactSliderOnTVSpeakers`. It saves a `speakers-panel` screenshot in the result bundle.
- **Receiver steps.** Scripted: `$V journey "$RUN" testReceiverPanelOffersHoldableStepsNotASlider`. It saves a `receiver-panel` screenshot. Export with `xcrun xcresulttool export attachments --path <bundle> --output-path <dir>`.
- **Power off.** Tap `Turn off TV`, choose `Cancel`, then again and choose `Turn Off`. Scripted: `$V journey "$RUN" testPowerButtonAsksBeforeTurningOffTheTV`. Cancel leaves no `Demo: TV off`; Turn Off shows it.
- **Power wake.** Launch with `-tvHost 192.168.254.238 -wakeMAC.192.168.254.238 02:00:00:12:34:56 -tvReconnectPaused NO`, tap `Turn on TV`. Scripted: `$V journey "$RUN" testPowerWakesASleepingTVWithoutAskingToTurnItOff`. Expect a `Wake requested…` (or network error) notice and no confirmation.

## Gotchas

- XCUITest's `adjust(toNormalizedSliderPosition:)` does not work on the custom bar; drag between absolute screen points taken from `volumeSlider.frame`.
- The first demo action adds the notice line, which pushes the remote down about 35 pt. The panel is pinned where it opened, so a drag still lands on the bar.
- On a real receiver, how far one step moves depends on pace (measured on the user's setup: slow taps can drop steps, rapid ones accelerate). Only the real TV and receiver show that.
- The simulator proves a wake packet was attempted, not that the TV woke. That needs the real TV.
- When a real TV does not report playback state, Play/Pause offers a Play or Pause choice. Demo mode never does this.
