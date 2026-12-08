# Inputs

The Inputs sheet lists the TV's external ports, including disconnected ones, and switches to the one you tap.

## Sub-features

- `inputs-list` shows each port with its connection state.
- `inputs-switch` tapping a port switches the TV to it.

## How to get to it (user POV)

- `Inputs` on the remote (sheet titled `Inputs`, rows `input-<id>`, toolbar `Refresh` and `Done`).

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch; demo inputs `HDMI 1` (connected) and `HDMI 2` (disconnected).

- **Open.** Tap `Inputs`. The sheet lists `HDMI 1` and `HDMI 2`.
- **Switch.** Tap `HDMI 1` (`input-HDMI_1`). Notice `Demo: HDMI 1` (check after `Done` if the sheet stays open).
- **Proof.** Screenshot of the list and of the notice. No journey covers Inputs; drive by hand.

## Gotchas

- `Refresh` does nothing in demo mode; the list is fixed.
