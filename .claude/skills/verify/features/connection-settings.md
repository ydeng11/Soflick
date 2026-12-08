# Connection settings

Connection settings holds the TV address, the connect and disconnect controls, and the Wake-on-LAN MAC address with its help text. When disconnected, the remote disables its controls. When a TV with a known MAC is asleep, tapping a TV control asks it to wake.

## Sub-features

- `conn-disconnected` with reconnect paused, the status reads `Not connected` and controls are disabled.
- `conn-sheet` the sheet shows `TV IP address` and `Connect to TV`.
- `conn-mac` a saved MAC shows in `TV MAC address`; `About TV MAC address` reveals the help and `Close help` hides it.
- `conn-wake` with a host and MAC set, TV controls stay enabled; opening settings does not wake, and tapping `Keyboard` does.

## How to get to it (user POV)

- The sliders button at the top right (`Connection settings`).
- `Set up TV connection` on the remote when no TV is configured.

## Driving it with soflick-verify

Preconditions:

- Non-demo launches with the defaults given below. These launches do not use `--demo`, so the app may try the network: use only the 192.168.254.x test addresses shown here, which no TV answers.

- **Disconnected.** `$V launch "$RUN" -tvReconnectPaused YES`. Scripted: `$V journey "$RUN" testDisconnectedControlsAndSetupAreHonest`. `Not connected`; `OK`, `Cursor touchpad` and the volume and playback keys are disabled; the sheet shows `Connect to TV`.
- **MAC and help.** `$V launch "$RUN" -tvHost 192.168.254.231 '-discoveredWakeMACs.192.168.254.231' '("02:00:00:12:34:56")' -tvReconnectPaused YES`. Scripted: `$V journey "$RUN" testStoredMACIsVisibleAndHelpIsShownOnlyOnRequest`. The field shows `02:00:00:12:34:56`; the help text containing `TV On With Mobile` appears only after `About TV MAC address`.
- **Wake on tap.** `$V launch "$RUN" -tvHost 192.168.254.237 -wakeMAC.192.168.254.237 02:00:00:12:34:56 -tvReconnectPaused NO`. Scripted: `$V journey "$RUN" testConfiguredSleepingTVOffersRemoteControlsWithoutWakingFromSettings`. Opening and closing settings shows no wake message; tapping `Keyboard` shows `Wake requested…`, `Join the same local network…` or `Wake request failed…`, and the keyboard panel does not open.
- **Proof.** Screenshots of each state.

## Gotchas

- `wake-requested` text proves the app tried to send a magic packet, not that a TV woke. Real wake is in `docs/device-validation.md`.
- `Disconnect` sets `tvReconnectPaused`, which survives relaunch. Launch again with the argument you need.
