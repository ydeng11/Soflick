# Touchpad and scroll strip

The large touchpad moves the TV cursor while you slide and clicks on tap. The `Scroll` strip on its right scrolls the TV page. Neither gesture may scroll the phone's own remote screen.

## Sub-features

- `pad-move` a drag moves the cursor; lifting does not click.
- `pad-click` a tap clicks under the cursor.
- `strip-scroll` swiping up on the strip scrolls the TV page down; swiping down scrolls it up; tapping the strip does nothing.
- `pad-no-phone-scroll` the remote screen stays put during either gesture.

## How to get to it (user POV)

- The touchpad (`Cursor touchpad`) in the middle of the remote.
- The `Scroll` strip (`TV page scroll strip`) at the pad's right edge.

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch; `$V doctor "$RUN"` all `ok`.

- **Move and click.** Tap the pad center, then drag from the center by (85, -65) pt. Scripted: `$V journey "$RUN" testTouchpadMovesTheCursorWithoutScrollingAndTapsSelect`. The tap shows `Demo: Cursor click`; the drag shows `Demo: Cursor moved` and the pad's top edge stays where it was.
- **Scroll strip.** Swipe up starting on the strip, then swipe down, then tap it. Scripted: `$V journey "$RUN" testScrollStripKeepsTheGestureWhereItStarted`. Notices `Demo: Scroll down`, then `Demo: Scroll up`; the tap leaves the notice unchanged.
- **Proof.** Before and after screenshots showing the notice and the pad in the same place.

## Gotchas

- A drag that starts within 4 pt of the screen edge triggers an iOS system gesture; start well inside the pad.
- A drag that starts on the strip stays a scroll even after leaving it, and a drag from the pad onto the strip stays a cursor move. Test both directions.
