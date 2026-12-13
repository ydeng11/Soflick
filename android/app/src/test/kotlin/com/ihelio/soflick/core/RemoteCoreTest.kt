package com.ihelio.soflick.core

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

private fun assertRejects(block: () -> Unit) {
    try { block() } catch (e: RemoteException) { return }
    fail("Expected a RemoteException")
}

class TvEndpointTest {
    @Test fun onlyPrivateIPv4CanBeUsedAsTvEndpoint() {
        assertEquals("wss://10.0.0.9:3001/", TvEndpoint.parse("10.0.0.9").url)
        for (host in listOf("example.com", "8.8.8.8", "127.0.0.1", "10.0.0.9/path", "10.0.0.999", "172.32.0.1", "10.0.0.09", "+10.0.0.9", "")) {
            assertRejects { TvEndpoint.parse(host) }
        }
        TvEndpoint.parse("192.168.1.2")
        TvEndpoint.parse("172.16.0.1")
    }

    @Test fun pointerCannotRedirectCredentialsToAnotherDevice() {
        val tv = TvEndpoint.parse("10.0.0.9")
        tv.pointerUrl("wss://10.0.0.9:3001/resources/pointer")
        for (url in listOf("wss://10.0.0.8:3001/", "wss://evil.test/", "ws://10.0.0.9:3000/", "wss://user@10.0.0.9:3001/", "wss://10.0.0.9/", "wss://10.0.0.9:3001/#x", "not a url")) {
            assertRejects { tv.pointerUrl(url) }
        }
    }
}

class WakePacketTest {
    @Test fun magicPacketAddressesOnlyTheConfiguredAdapter() {
        val mac = byteArrayOf(0x02, 0x0B, 0xCD.toByte(), 0xEF.toByte(), 0x01, 0x23)
        val expected = ByteArray(6) { -1 } + (0 until 16).flatMap { mac.toList() }
        for (input in listOf("02:0b:CD:ef:01:23", "02-0B-CD-EF-01-23", "020BCDEF0123", " 02:0B:CD:EF:01:23\n")) {
            assertEquals(input, expected.toList(), WakePacket.parse(input)!!.data.toList())
        }
        assertEquals("02:0B:CD:EF:01:23", WakePacket.parse("020bcdef0123")!!.address)
        assertEquals(102, expected.size)
    }

    @Test fun invalidOrNonDeviceAddressesCannotEnableWake() {
        for (input in listOf("", "02:03:04:05:06", "02:03:04:05:06:GG", "0:203:04:05:06:07", "00:00:00:00:00:00", "FF:FF:FF:FF:FF:FF", "01:00:5E:00:00:01", "０２:11:22:33:44:55")) {
            assertNull(input, WakePacket.parse(input))
        }
    }
}

class ButtonTest {
    @Test fun volumeKeysUseTheTvAudioServiceNotThePointerSocket() {
        // LG routes volume through ssap://audio on the main connection; pointer-socket
        // VOLUMEUP/VOLUMEDOWN frames are dropped by the TV, so the buttons did nothing.
        assertEquals("audio/volumeUp", RemoteButton.VolumeUp.audioRequest)
        assertEquals("audio/volumeDown", RemoteButton.VolumeDown.audioRequest)
        for (button in RemoteButton.entries.filter { it != RemoteButton.VolumeUp && it != RemoteButton.VolumeDown }) {
            assertNull("${button.wireName} must stay a pointer key", button.audioRequest)
        }
    }

    @Test fun arrowAndMediaButtonsUseTheExactLgKeyNames() {
        val expected = listOf(
            RemoteButton.Up to "UP", RemoteButton.Down to "DOWN", RemoteButton.Left to "LEFT", RemoteButton.Right to "RIGHT",
            RemoteButton.Rewind to "REWIND", RemoteButton.FastForward to "FASTFORWARD", RemoteButton.Settings to "MENU",
            RemoteButton.Ok to "ENTER", RemoteButton.Back to "BACK", RemoteButton.Home to "HOME",
        )
        for ((button, name) in expected) {
            assertEquals("The TV only understands these exact LG key names, so $name must not be renamed", "type:button\nname:$name\n\n", button.frame)
        }
    }

    @Test fun appIdsMatchTheTvPackageNames() {
        assertEquals(
            setOf("youtube.leanback.v4", "com.biliwebos.app", "org.sostk.wpebrowser", "space.nuvio.webos", "org.jellyfin.webos"),
            TvApp.entries.map { it.id }.toSet(),
        )
        assertEquals("YouTube AdFree", TvApp.byId("youtube.leanback.v4")!!.displayName)
    }
}

class PointerQueueTest {
    @Test fun pendingMotionCombinesBothAxesWithoutOvertakingClicksOrButtons() {
        val queue = PointerQueue()
        queue.append(PointerCommand.Move(1.25, -4.0))
        queue.append(PointerCommand.Move(2.0, 1.0))
        queue.append(PointerCommand.Click)
        queue.append(PointerCommand.Move(-1.0, 0.5))
        queue.append(PointerCommand.Button(RemoteButton.Back))

        assertEquals("type:move\ndx:3.25\ndy:-3.0\ndown:0\n\n", queue.nextFrame())
        assertEquals("Tap must select where the preceding drag landed", "type:click\n\n", queue.nextFrame())
        assertEquals("type:move\ndx:-1.0\ndy:0.5\ndown:0\n\n", queue.nextFrame())
        assertEquals(RemoteButton.Back.frame, queue.nextFrame())
        assertNull(queue.nextFrame())
    }

    @Test fun wheelStepsCombineWithoutOvertakingPointerMovesOrClicks() {
        val queue = PointerQueue()
        queue.append(PointerCommand.Scroll(0))
        queue.append(PointerCommand.Move(4.0, 2.0))
        queue.append(PointerCommand.Scroll(1))
        queue.append(PointerCommand.Scroll(2))
        queue.append(PointerCommand.Scroll(-2))
        queue.append(PointerCommand.Click)
        queue.append(PointerCommand.Scroll(-1))

        assertEquals("type:move\ndx:4.0\ndy:2.0\ndown:0\n\n", queue.nextFrame())
        assertEquals("type:scroll\ndx:0\ndy:3\n\n", queue.nextFrame())
        assertEquals("Reversing at the end of a page must still scroll back", "type:scroll\ndx:0\ndy:-2\n\n", queue.nextFrame())
        assertEquals("A tap after scrolling must act on the scrolled page", "type:click\n\n", queue.nextFrame())
        assertEquals("type:scroll\ndx:0\ndy:-1\n\n", queue.nextFrame())
        assertNull(queue.nextFrame())
    }

    @Test fun volumeRockerSendsOneNativeRemoteKeyPerTap() {
        val queue = PointerQueue()
        for (key in listOf(RemoteButton.VolumeUp, RemoteButton.VolumeDown, RemoteButton.Mute)) queue.append(PointerCommand.Button(key))
        for (name in listOf("VOLUMEUP", "VOLUMEDOWN", "MUTE")) assertEquals("type:button\nname:$name\n\n", queue.nextFrame())
        assertNull(queue.nextFrame())
    }

    @Test fun stationaryFingerProducesNoPointerTraffic() {
        val queue = PointerQueue()
        queue.append(PointerCommand.Move(0.0, 0.0))
        assertNull(queue.nextFrame())
    }

    @Test fun motionThatCancelsOutSendsNothing() {
        val queue = PointerQueue()
        queue.append(PointerCommand.Move(3.0, 1.0))
        queue.append(PointerCommand.Move(-3.0, -1.0))
        assertNull(queue.nextFrame())
    }

    @Test fun motionNeverPrintsInExponentNotation() {
        // The TV parses plain decimals only; Kotlin's Double.toString would give "1.0E-4" and "1.0E7".
        val queue = PointerQueue()
        queue.append(PointerCommand.Move(0.0001, 12345678.0))
        val frame = queue.nextFrame()!!
        assertFalse(frame, frame.contains('E') || frame.contains(','))
        assertTrue(frame, frame.startsWith("type:move\ndx:0.0001"))
        assertTrue(frame, frame.contains("dy:12345678.0\n"))
    }

    @Test fun touchpadEdgesActAsArrowKeysAndCenterClicks() {
        // One pad replaces the separate D-pad: edge taps move TV focus, the center keeps pointer clicks.
        fun frame(x: Double, y: Double) = PointerQueue().also { it.append(PointerCommand.tap(x, y)) }.nextFrame()
        assertEquals(RemoteButton.Up.frame, frame(0.5, 0.05))
        assertEquals(RemoteButton.Down.frame, frame(0.5, 0.95))
        assertEquals(RemoteButton.Left.frame, frame(0.05, 0.5))
        assertEquals(RemoteButton.Right.frame, frame(0.95, 0.5))
        assertEquals("Center taps must still click under the cursor", "type:click\n\n", frame(0.5, 0.5))
        assertEquals("Corners resolve to the top/bottom band", RemoteButton.Up.frame, frame(0.05, 0.05))
    }
}

class PlaybackActionTest {
    private fun players(vararg json: String) = json.map { JSONObject(it) }

    @Test fun toggleUsesOnlyTheActivePlayersReportedState() {
        val both = players("""{"appId":"music","playState":"paused"}""", """{"appId":"netflix","playState":"playing"}""")
        assertEquals(PlaybackAction.Pause, PlaybackAction.toggle(both, "netflix"))
        assertEquals(PlaybackAction.Play, PlaybackAction.toggle(both, "music"))
        assertNull("Two different players cannot determine a single toggle action", PlaybackAction.toggle(both, null))
        assertNull(PlaybackAction.toggle(both, "browser"))
        assertNull(PlaybackAction.toggle(players("""{"playState":"starting"}"""), null))
        assertNull(PlaybackAction.toggle(emptyList(), null))
        assertEquals(PlaybackAction.Play, PlaybackAction.toggle(players("""{"appId":"netflix","playState":"paused"}"""), null))
    }
}

class WireTest {
    @Test fun registrationUsesOwnKeyAndUnsignedMinimalManifest() {
        val json = JSONObject(Wire.registration("own-key"))
        val payload = json.getJSONObject("payload")
        assertEquals("own-key", payload.getString("client-key"))
        assertEquals(false, payload.get("forcePairing"))
        val manifest = payload.getJSONObject("manifest")
        assertFalse(manifest.has("signatures"))
        val permissions = (0 until manifest.getJSONArray("permissions").length()).map { manifest.getJSONArray("permissions").getString(it) }.toSet()
        assertEquals(
            "Pairing must allow network adapter discovery, power off and TV controls",
            setOf("CONTROL_INPUT_JOYSTICK", "CONTROL_AUDIO", "CONTROL_INPUT_MEDIA_PLAYBACK", "LAUNCH", "CONTROL_MOUSE_AND_KEYBOARD", "READ_INSTALLED_APPS", "READ_INPUT_DEVICE_LIST", "CONTROL_INPUT_TV", "CONTROL_INPUT_TEXT", "READ_RUNNING_APPS", "READ_NETWORK_STATE", "CONTROL_POWER"),
            permissions,
        )
        assertFalse(JSONObject(Wire.registration(null)).getJSONObject("payload").has("client-key"))
    }

    @Test fun requestsAreDeterministicAndKeepSlashesUnescaped() {
        // Sorted keys and raw slashes make the bytes identical whichever org.json implementation runs.
        assertEquals(
            """{"id":"1","payload":{"a":1,"z":"q\"\n"},"type":"request","uri":"ssap://media.controls/play"}""",
            Wire.request("1", "media.controls/play", mapOf("z" to "q\"\n", "a" to 1)),
        )
        assertTrue(Wire.request("play", "media.controls/play").contains("ssap://media.controls/play"))
        assertEquals("""{"id":"v","payload":{},"type":"subscribe","uri":"ssap://audio/getVolume"}""", Wire.subscribe("v", "audio/getVolume"))
    }

    @Test fun promptAcknowledgementDoesNotMeanPaired() {
        var pairing = PairingState()
        pairing = pairing.receive("""{"id":"register_0","type":"response","payload":{"pairingType":"PROMPT"}}""")
        assertEquals(PairingState.Phase.AwaitingApproval, pairing.phase)
        assertNull(pairing.key)
        pairing = pairing.receive("""{"id":"register_0","type":"registered","payload":{"client-key":"new-key"}}""")
        assertEquals(PairingState.Phase.Ready, pairing.phase)
        assertEquals("new-key", pairing.key)
    }

    @Test fun reconnectCanReuseOnlyThisClientsExistingKey() {
        val pairing = PairingState("this-phones-key").receive("""{"id":"register_0","type":"registered","payload":{}}""")
        assertEquals(PairingState.Phase.Ready, pairing.phase)
        assertEquals("this-phones-key", pairing.key)
    }

    @Test fun pairingFailureAndMissingKeyNeverEnableControls() {
        var pairing = PairingState().receive("""{"id":"register_0","type":"registered","payload":{}}""")
        assertTrue(pairing.phase is PairingState.Phase.Failed)
        pairing = pairing.receive("""{"id":"register_0","type":"error","error":"403 cancelled"}""")
        assertEquals(PairingState.Phase.Failed("403 cancelled"), pairing.phase)
    }

    @Test fun messagesForOtherRequestsDoNotTouchPairing() {
        val pairing = PairingState().receive("""{"id":"pointer","type":"error","payload":{}}""")
        assertEquals(PairingState.Phase.Connecting, pairing.phase)
    }
}

class JsonStrictnessTest {
    @Test fun aStringIsNeverABooleanAndNullIsNeverAValue() {
        val payload = JSONObject("""{"returnValue":"false","a":null,"b":"true","n":7.5,"ok":7.0,"flag":true}""")
        assertNull(payload.bool("returnValue"))
        assertNull(payload.str("a"))
        assertNull(payload.bool("b"))
        assertNull("A fractional level is not a level", payload.int("n"))
        assertEquals(7, payload.int("ok"))
        assertNull("A Boolean is not a number", payload.int("flag"))
        // "returnValue":"false" is not the TV refusing the request, so a catalog must still decode.
        assertEquals(emptyList<InstalledApp>(), InstalledApp.decodeCatalog(JSONObject("""{"returnValue":"false","apps":[]}""")))
    }

    @Test fun anArrayWithAnyNonObjectIsRejectedWhole() {
        assertNull(JSONObject("""{"apps":[{"id":"a"},"x"]}""").objects("apps"))
        assertNotNull(JSONObject("""{"apps":[{"id":"a"}]}""").objects("apps"))
    }
}
