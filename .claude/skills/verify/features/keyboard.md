# TV keyboard

When the TV reports a focused text field, a compact typing bar and the iPhone keyboard open. Committed text streams to the TV; Go waits for edits to land, sends Enter once and closes the bar.

## Sub-features

- `kb-open` `Keyboard` opens the bar (`tvKeyboardPanel`).
- `kb-type` text typed into `Text composer` is sent as committed edits.
- `kb-go` Go confirms the text and closes the bar.
- `kb-cancel` `Cancel` closes without submitting.
- `kb-pinyin` unfinished Pinyin stays on the phone until committed.

## How to get to it (user POV)

- The `Keyboard` key in the key row.
- Automatically, when a real TV reports native field focus.

## Driving it with soflick-verify

Preconditions:

- Fresh demo launch; `$V doctor "$RUN"` all `ok`.

- **Open, type, Go.** Tap `Keyboard`, tap `Text composer`, type `hello`, tap `Go` on the iPhone keyboard. Scripted: `$V journey "$RUN" testDemoRemoteAndChineseComposerFlowWithoutNetwork`. `tvKeyboardPanel` appears without `Target app` or `Send text` buttons; after Go, `Demo: text confirmed`.
- **Cancel.** Open the bar again, type, tap `Cancel`. The panel closes and no `Demo: text confirmed` appears.
- **Proof.** Screenshot with the panel open and text entered, then after Go.

## Gotchas

- The simulator may hide the software keyboard when a hardware keyboard is attached. Use `set_keyboard` `show` in the Simulator tool, or the journey, which types through XCUITest.
- Pinyin candidate behavior needs the Chinese keyboard added on the simulator. The seed simulator has none, so report `kb-pinyin` as unverified unless you add it. `AppTests/ComposerTests.swift` covers it at unit level.
- Automatic opening needs a real TV's focus event; demo mode cannot prove it.
