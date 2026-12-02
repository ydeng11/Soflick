# Connection and device validation

## Connect

1. Put the iPhone and LG webOS TV on the same trusted home network. Guest-network isolation may prevent a connection.
2. Find the TV's private IPv4 address in its network settings.
3. In Soflick, open Connection settings and replace the sample address with your TV's address.
4. Allow iOS local-network access, then connect and approve the prompt on the intended TV.
5. Wait for registered/ready status before using controls. A protocol response indicating that pairing was requested does not prove that a prompt appeared or was approved.

The app accepts private IPv4 addresses. Commands use SSAP over `wss://<TV-address>:3001/` and the TV's separate pointer socket. The pointer URL must use the same host, TLS port and transport.

## Certificate and pairing storage

For first pairing, Soflick holds the TV certificate's SHA-256 fingerprint for the connection attempt. Only successful registration with a usable client key saves that fingerprint and pairing key in device-only Keychain items. This is trust on first use; verify that you are connecting to the intended TV on your trusted LAN. No iPhone certificate profile is required.

Later connections and the pointer socket require the saved certificate. If the certificate changes, Soflick stops and asks for explicit approval. Verify the TV address before choosing **Approve certificate and pair again**, then approve fresh pairing on the TV. New credentials are saved only after registration succeeds.

If previously granted permissions do not allow keyboard or input operations, choose **Pair again for input access** and approve the new TV prompt. Optional permission failures should not erase known favorites or disable ordinary controls.

The app disconnects when it enters the background. Reconnect manually after returning.

## Apps, inputs and favorites

**Apps** searches and launches the installed-app catalog reported by the TV. **Inputs** lists external ports separately, including disconnected ports. Choose favorites in Apps and drag to reorder them. The selection and order are stored separately for each configured TV address.

A successful catalog refresh removes uninstalled favorites. A failed refresh preserves the previously known list and selection.

## Native TV keyboard

Focus a supported text field on the TV while Soflick is open. When the TV reports native field focus, a compact typing bar and the iPhone keyboard open automatically. The Keyboard button can also open the bar while waiting for a reported field.

Committed edits stream to the TV. Marked Pinyin candidates remain local until committed. The blank phone editor tracks the phone's contribution; it does not mirror text already in the TV field. Clear deletes the phone's contribution. Go / Return waits for pending edits to be acknowledged, sends Enter once and closes the bar. Cancel closes it without submitting or undoing text already sent.

A field change, app change, blur or disconnect cancels the old typing session. A rejected edit or lost acknowledgement stops typing without automatic retry or Enter. Inspect the TV field before starting a new session.

Custom app keyboards may not report native focus. In particular, YouTube search compatibility is not established for every version. A successful native-field test does not prove custom-keyboard compatibility. The ordinary app does not require a helper link or app picker.

## Hardware validation checklist

- Approve pairing on the intended TV; confirm reconnect with Soflick's own saved credentials.
- Check all navigation directions, swipes, focused-item OK, Back and Home.
- Check volume up/down, mute, Play and Pause during playback.
- Search and launch an installed app, choose/reorder favorites and reconnect.
- Switch an external input and return to the desired app.
- Focus a native TV field, commit text, delete/retype and submit exactly once.
- For Pinyin, confirm unfinished candidates remain local and committed Chinese reaches the TV before submission.
- Check app/field changes and a disconnect during typing.
- Test custom search keyboards separately and record the TV model, firmware, app version and visible outcome.

Soflick does not implement automatic TV discovery, waking a powered-off TV, Siri shortcuts, lock-screen controls or a keyboard popup while the app is closed.
