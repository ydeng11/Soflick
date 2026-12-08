# Apps and favorites

The favorites row launches chosen TV apps in one tap. The Apps sheet searches and launches any installed app, and in edit mode chooses and reorders favorites, which persist per TV.

## Sub-features

- `fav-launch` tapping a favorite launches it.
- `apps-launch` the Apps sheet launches any listed app.
- `fav-choose` edit mode toggles an app's favorite state.
- `fav-reorder` dragging a favorite's handle reorders the row.
- `fav-persist` the selection and order survive a relaunch.

## How to get to it (user POV)

- The `FAVORITES` row at the bottom of the remote (`shortcut-<appId>`).
- `Apps` in the remote (opens the sheet titled `Apps`, rows `launch-<appId>`).
- `Edit` next to FAVORITES (`Edit favorites`; rows `choose-<appId>`, handles `Reorder <title>`).

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch; favorites `YouTube AdFree`, `BiliTV`, `Wren`, `Nuvio`.

- **Launch a favorite.** Tap `BiliTV`. Notice `Demo: BiliTV`.
- **Launch from Apps.** Tap `Apps`, then `Netflix` (`launch-netflix`). Notice `Demo: Netflix`.
- **Choose, reorder, persist.** Tap `Edit favorites`, make only `BiliTV` and `Netflix` favorites, drag `Reorder Netflix` above BiliTV, tap `Done`, relaunch. Scripted: `$V journey "$RUN" testFavoriteSelectionReorderingAndRelaunchPersistence`. After the relaunch, `shortcut-netflix` sits left of `shortcut-com.biliwebos.app`, and tapping it shows `Demo: Netflix`.
- **Proof.** Screenshots of the favorites row before the edit, after Done, and after `$V launch "$RUN"`.

## Gotchas

- Demo favorites are stored under `favoriteApps.demo`; a run that already edited them no longer matches the baseline. Use a fresh run or set `-favoriteApps.demo` on launch.
- Rows below the fold need a swipe before they can be tapped.
