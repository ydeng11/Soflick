# Volume, playback and power

A vertical volume rocker, like the VOL rocker on LG's Magic Remote, stands to the right of the Apps/Inputs and media rows, under the touchpad's scroll strip: `Volume up` on top, `Volume down` below, sent as `audio/volumeUp`/`audio/volumeDown` (these also reach a receiver or soundbar over HDMI-CEC), with the level between them when the TV reports one for its own speakers. Mute is the fourth button of the media row, after Rewind, Play/Pause and Fast forward. A single Play/Pause button toggles playback. Power asks before turning a connected TV off, and wakes a sleeping one with Wake-on-LAN.

## Sub-features

- `vol-steps` `Volume up`/`Volume down` show `Demo: VOLUMEUP`/`Demo: VOLUMEDOWN` in demo (live: `audio/volumeUp`/`audio/volumeDown`) and stand in the rocker beside the media rows.
- `vol-mute` the speaker toggles `Mute`/`Unmute`; `volumeStatus` reads `Muted`, then the level.
- `vol-level` `volumeStatus` appears only when the TV reports a level for its own speakers.
- `play-toggle` `Play/Pause` alternates `Pause` and `Play`.
- `power-confirm` `Turn off TV` asks; `Cancel` sends nothing, `Turn Off` sends power off.
- `power-wake` with the TV not connected and a wake address saved, the button reads `Turn on TV` and sends Wake-on-LAN without asking.

## How to get to it (user POV)

- The vertical rocker right of the Apps/Inputs and media rows; the speaker button at the end of the media row.
- The Play/Pause button of the media row.
- The power button at the top right of the header.

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch (volume `12`, unmuted, playing); `$V doctor "$RUN"` all `ok`.

- **Steps and mute.** Tap `Volume up`, `Volume down`, `Mute`, `Unmute`. Scripted: `$V journey "$RUN" testVolumeRockerStandsBesideTheMediaRowsWithRoomyKeys`. Notices `Demo: VOLUMEUP`, `Demo: VOLUMEDOWN`, `Demo: Muted` (status `Muted`), `Demo: Unmuted` (status `12`), then `Demo: Pause`, `Demo: Play`.
- **Power off.** Tap `Turn off TV`, choose `Cancel`, then again and choose `Turn Off`. Scripted: `$V journey "$RUN" testPowerButtonAsksBeforeTurningOffTheTV`. Cancel leaves no `Demo: TV off`; Turn Off shows it.
- **Power wake.** Launch with `-tvHost 192.168.254.238 -wakeMAC.192.168.254.238 02:00:00:12:34:56 -tvReconnectPaused NO`, tap `Turn on TV`. Scripted: `$V journey "$RUN" testPowerWakesASleepingTVWithoutAskingToTurnItOff`. Expect a `Wake requested…` (or network error) notice and no confirmation.
- **Proof.** Screenshots of the media row before and after each step; check `Apps` and `Inputs` stay on one line.

## Gotchas

- Demo volume keys do not change the shown level; only a real TV's volume subscription updates it.
- Demo mode always reports a level, so the no-level case (receiver audio) is covered only by `AppTests`.
- The simulator proves a wake packet was attempted, not that the TV woke. That needs the real TV.
- When a real TV does not report playback state, Play/Pause offers a Play or Pause choice. Demo mode never does this.
