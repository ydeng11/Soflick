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

If previously granted permissions do not allow keyboard or input operations, choose **Pair again for input access** and approve the new TV prompt. Soflick shows this option only after the TV refuses keyboard detection or power off. Optional permission failures should not erase known favorites or disable ordinary controls.

Soflick closes its sockets in the background and reconnects to the saved TV when you return or relaunch. If the TV or Wi-Fi is temporarily unavailable, the remote retries while open, with delays increasing to 30 seconds. Choosing **Disconnect** pauses reconnection across launches until you choose **Connect to TV**. A rejected pairing or changed certificate requires your attention.

## Wake-on-LAN

Connect while the TV is on. Soflick asks the paired TV for its Ethernet and Wi-Fi MAC addresses and saves them for that IPv4 address. When the TV omits adapter status, a wake press targets both reported addresses. Connection settings also accepts a manual override. Choose **Use automatic detection** to restore the detected addresses. Clear the field to disable wake, or choose Disconnect to pause both wake and reconnection. The TV must have standby network wake enabled and share a subnet with the phone.

A TV-control tap while disconnected sends the 102-byte magic packet on UDP port 9. The sender tries the TV’s IP and the local subnet broadcast address. Standard iOS signing supports unicast. Delivery after the TV’s address resolution entry expires depends on whether its standby adapter still answers ARP. For broadcast delivery on iPhone, enable Multicast Networking for the app’s signing team and target, and sign with a provisioning profile that includes the entitlement. [Apple local network requirements](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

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
- Put the configured TV in standby. Open Soflick, open and close Connection settings, then drag the touchpad. Confirm the TV stays asleep through connection retries. Tap Volume up, confirm the TV wakes without changing the volume, wait for the connected status, then tap again and confirm the volume changes. Repeat after a longer standby to check wake reliability on your network.
- Slide slowly, quickly and diagonally on the touchpad. Check that the TV cursor follows during the drag, lifting stops movement, and tapping selects the item under the cursor. Also check focused-item OK, Back and Home.
- Tap + and − and confirm the TV volume rises and falls. Tap the speaker twice to mute and unmute. During a video, tap Play/Pause twice and confirm pause then resume. Pause with the TV remote and check that the next phone tap resumes.
- Search and launch an installed app, choose/reorder favorites and reconnect.
- Switch an external input and return to the desired app.
- Focus a native TV field, commit text, delete/retype and submit exactly once.
- For Pinyin, confirm unfinished candidates remain local and committed Chinese reaches the TV before submission.
- Check app/field changes and a disconnect during typing.
- Test custom search keyboards separately and record the TV model, firmware, app version and visible outcome.

Soflick does not implement automatic TV discovery, lock-screen controls or a keyboard popup while the app is closed.

## Siri

Only a physical iPhone and TV can show these. Pair the TV in the app once, then force-quit Soflick and lock the phone for each check.

The first spoken command asks "Turn on "Soflick" shortcuts with Siri?". Tap **Turn On**, then say the command again.

- Say "Turn on the TV with Soflick" with the TV in standby, and confirm it wakes. Repeat after connecting once, since the wake address is learned from the TV.
- Say "Turn off the TV with Soflick", confirm Siri asks first, and confirm the TV turns off.
- With the TV on, say "Turn the TV volume up with Soflick", "Set the TV volume with Soflick" (answer with a level) and "Mute the TV sound with Soflick", then "Pause the TV with Soflick" during a video.
- Connect once in the app, then force-quit Soflick. With the TV on, say "Open YouTube with Soflick" and "Switch to HDMI 2 with Soflick". Confirm Siri recognizes the names from the saved lists and the TV changes. Repeat with "via Soflick" in place of "with Soflick".
- Tap Disconnect in the app, say a command, and confirm Siri reports the TV is disconnected instead of reconnecting.
- Say a command with the TV unplugged and confirm Siri answers within about ten seconds.
- Check that Soflick shows no connection afterwards, so a spoken command leaves nothing open in the background.

## Mic button

Needs the real phone; the simulator cannot prove speech recognition or the TV.

1. Tap the mic button. First use asks for Microphone and Speech Recognition access; the prompts show Soflick's explanation text. Deny one and confirm the notice tells you to allow both in Settings.
2. With English selected, say "open Jellyfin" and confirm the card shows your words live and the TV launches the app. Repeat with "volume 20", "switch to HDMI 2", "mute", "pause".
3. Switch the card to 中文 (listening restarts), then say "打开Jellyfin", "音量调到二十", "切换到HDMI 2", "静音".
4. Say an app by its TV title without the word "open" (for example "Netflix") and confirm it launches.
5. Say "turn off the TV" and confirm the "Turn off the TV?" dialog appears and nothing is sent until you choose Turn Off.
6. Say nonsense and confirm the notice reads what Soflick heard. Tap Done before you say anything and confirm the notice reads "Didn’t catch that. Try again." Tap outside the card, or leave the app while listening, and confirm nothing runs.
7. Quit and reopen the app; confirm the language you picked is still selected.
