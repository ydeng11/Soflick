# Remote keys

The row of hardware-style keys and the touchpad edges send single key presses to the TV: navigation, OK, Home, the TV settings menu, and media skip.

## Sub-features

- `keys-nav` Back, OK and Home send `BACK`, `ENTER`, `HOME`.
- `keys-settings` the gear sends `MENU`.
- `keys-media` Rewind and Fast forward send `REWIND`, `FASTFORWARD`.
- `keys-edges` tapping the top, bottom, left or right edge of the touchpad sends `UP`, `DOWN`, `LEFT`, `RIGHT`, and the center still clicks.

## How to get to it (user POV)

- The key row under the touchpad: `Back`, `OK`, `Home`, `TV settings`, `Keyboard`.
- The media row: `Rewind`, `Play/Pause`, `Fast forward`.
- The touchpad edges (chevrons drawn at each edge).

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch; `$V doctor "$RUN"` all `ok`.

- **Media and settings keys.** Tap `Rewind`, `Fast forward`, `TV settings`, `OK`. Scripted: `$V journey "$RUN" testMediaAndSettingsKeysReachTheTV`. Each tap shows `Demo: REWIND`, `Demo: FASTFORWARD`, `Demo: MENU`, `Demo: ENTER`.
- **Back and Home.** Tap `Back`, then `Home`. No journey covers these; drive by hand. Notices `Demo: BACK`, `Demo: HOME`.
- **Edge arrows.** Tap the touchpad at 8% in from each edge, then the center. Scripted: `$V journey "$RUN" testTouchpadEdgesSendArrowsAndCenterStillClicks`. Notices `Demo: UP`, `DOWN`, `LEFT`, `RIGHT`, then `Demo: Cursor click`.
- **Proof.** `$V shot "$RUN" remote-keys-<key>` after each tap, plus the journey `.xcresult`.

## Gotchas

- On the fresh demo layout (iPhone 17), Rewind is near (77, 599) pt before any notice and (77, 634) pt after. Screenshot first; don't reuse old coordinates.
- With the TV keyboard focused, OK reopens the typing bar instead of sending `ENTER`.
