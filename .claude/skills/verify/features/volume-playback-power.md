# Volume, playback and power

The volume row sets the TV volume with a slider (or step buttons when the TV reports no level, such as audio going to a receiver), mutes with one tap on the speaker, and a single Play/Pause button toggles playback. Power asks before turning the TV off.

## Sub-features

- `vol-slider` dragging the slider sets the level shown in `volumeStatus`.
- `vol-mute` the speaker toggles `Mute`/`Unmute`; the status reads `Muted`, then the earlier level.
- `vol-steps` `Volume up`/`Volume down` appear only when the TV reports no volume level.
- `play-toggle` `Play/Pause` alternates `Pause` and `Play`.
- `power-confirm` `Turn off TV` asks; `Cancel` sends nothing, `Turn Off` sends power off.

## How to get to it (user POV)

- The volume row near the bottom of the remote.
- The middle button of the media row.
- The power button at the top right of the header.

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch (volume `12`, unmuted, playing); `$V doctor "$RUN"` all `ok`.

- **Slider, mute, playback.** Drag `volumeSlider` to the middle, tap `Mute`, tap `Unmute`, tap `Play/Pause` twice. Scripted: `$V journey "$RUN" testVolumeSliderOneTapMuteAndSinglePlaybackButton`. Notices `Demo: Volume <n>`, `Demo: Muted` (status `Muted`), `Demo: Unmuted` (status back to `<n>`), `Demo: Pause`, `Demo: Play`.
- **Power.** Tap `Turn off TV`, choose `Cancel`, then again and choose `Turn Off`. Scripted: `$V journey "$RUN" testPowerButtonAsksBeforeTurningOffTheTV`. Cancel leaves no `Demo: TV off`; Turn Off shows it.
- **Proof.** Screenshots of the volume row before and after each step.

## Gotchas

- Demo mode always reports a volume level, so `vol-steps` cannot be reached in the simulator. Its unit coverage is in `AppTests`. Report it as unverified here.
- When a real TV does not report playback state, Play/Pause offers a Play or Pause choice. Demo mode never does this.
