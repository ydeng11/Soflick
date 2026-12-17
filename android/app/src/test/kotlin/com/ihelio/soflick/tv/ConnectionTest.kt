package com.ihelio.soflick.tv

import com.ihelio.soflick.core.RemoteException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

class ReconnectTest {
    private val lost = IOException("unreachable")

    @Test fun launchAndForegroundReconnectToAnExistingSavedAddressOnlyOnce() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = lost }
        val model = rig.model
        model.didBecomeActive(); model.didBecomeActive()
        runCurrent()
        assertEquals(1, rig.transport.connectAttempts)
        model.didEnterBackground()
        assertFalse(model.connecting)
        model.didBecomeActive()
        runCurrent()
        assertEquals("Returning to the remote must restore the saved TV", 2, rig.transport.connectAttempts)
    }

    @Test fun sampleAddressEditedAddressAndDemoStayOffline() = runTest {
        val rig = Rig(backgroundScope)
        rig.model.didBecomeActive()
        rig.settings.putString("tvHost", HOST)
        rig.model.host = "192.168.1.18"
        rig.model.didBecomeActive()
        Rig(backgroundScope, demo = true).model.didBecomeActive()
        runCurrent()
        assertEquals(0, rig.transport.connectAttempts)
    }

    @Test fun foregroundPreservesAPendingCertificateDecision() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.model.certificate = "changed certificate"
        rig.model.didEnterBackground()
        rig.model.didBecomeActive()
        runCurrent()
        assertEquals("A foreground event cannot approve a changed TV certificate", 0, rig.transport.connectAttempts)
        assertEquals("changed certificate", rig.model.certificate)
    }

    @Test fun disconnectSurvivesRelaunchAndConnectOptsBackIn() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = lost }
        rig.model.didBecomeActive(); runCurrent()
        rig.model.disconnect()
        val reopened = rig.relaunch(backgroundScope)
        reopened.model.didBecomeActive(); runCurrent()
        assertEquals("Manual Disconnect must remain in force after relaunch", 1, rig.transport.connectAttempts)
        reopened.model.connect(); runCurrent()
        reopened.model.didEnterBackground()
        reopened.model.didBecomeActive(); runCurrent()
        assertEquals(3, rig.transport.connectAttempts)
    }

    @Test fun invalidEditDoesNotResumeThePreviouslyDisconnectedTv() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.model.disconnect()
        rig.model.host = "invalid"
        rig.model.connect()
        rig.relaunch(backgroundScope).model.didBecomeActive()
        runCurrent()
        assertEquals(0, rig.transport.connectAttempts)
        assertEquals("Enter the TV’s private IPv4 address, such as 10.0.0.9.", rig.model.notice)
    }

    @Test fun transportLossRetriesWithBackoffAndBackgroundCancelsThePendingRetry() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", "02:11:22:33:44:55") })
        rig.transport.failure = lost
        rig.model.didBecomeActive(); runCurrent()
        assertEquals("Reconnecting in 1s…", rig.model.status)
        advanceTimeBy(1_001); runCurrent()
        assertEquals(2, rig.transport.connectAttempts)
        assertEquals("Reconnecting in 2s…", rig.model.status)
        rig.model.didEnterBackground()
        advanceTimeBy(60_000); runCurrent()
        assertEquals("A scheduled reconnect must be cancelled while backgrounded", 2, rig.transport.connectAttempts)
        assertTrue("Automatic reconnect must never wake the TV", rig.wakes.isEmpty())
    }

    @Test fun backoffDoublesUpToThirtySeconds() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = lost }
        rig.model.didBecomeActive(); runCurrent()
        val seen = mutableListOf(rig.model.status)
        repeat(6) {
            val seconds = rig.model.status.removePrefix("Reconnecting in ").removeSuffix("s…").toLong()
            advanceTimeBy(seconds * 1000 + 1); runCurrent()
            seen += rig.model.status
        }
        assertEquals(listOf(1, 2, 4, 8, 16, 30, 30).map { "Reconnecting in ${it}s…" }, seen)
    }

    @Test fun aSuccessfulConnectionResetsTheBackoff() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = lost }
        rig.model.didBecomeActive(); runCurrent()
        advanceTimeBy(1_001); runCurrent()
        assertEquals("Reconnecting in 2s…", rig.model.status)
        rig.transport.failure = null
        advanceTimeBy(2_001); runCurrent()
        assertTrue(rig.model.ready)
        rig.transport.control.close()
        rig.transport.pointer.close()
        runCurrent()
        assertEquals("Reconnecting in 1s…", rig.model.status)
    }
}

class ConnectionTest {
    @Test fun pairingSavesTheKeyAndPinOnlyOnceTheTvRegistersAndTheRemoteBecomesReady() = runTest {
        val rig = connected()
        assertEquals("Connected to LG TV", rig.model.status)
        assertEquals("new-key", rig.secrets.values["pairing:$HOST"])
        assertEquals("AA:BB:CC", rig.secrets.values["certificate:$HOST"])
        assertFalse(rig.settings.getBool("tvReconnectPaused"))
        assertEquals(listOf("wss://$HOST:3001/", "wss://$HOST:3001/resources/pointer"), rig.transport.urls)
    }

    @Test fun anApprovalPromptShowsAwaitingStatusAndNeverEnablesControls() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.pairsAutomatically = false
        rig.model.didBecomeActive(); runCurrent()
        rig.transport.control.push("""{"id":"register_0","type":"response","payload":{"pairingType":"PROMPT"}}""")
        runCurrent()
        assertEquals("Awaiting TV approval • check TV screen", rig.model.status)
        assertFalse(rig.model.ready)
        assertFalse("An unapproved prompt must not enable wake or controls", rig.model.remoteControlsEnabled)
        rig.model.performRemoteAction { throw AssertionError("The TV is still asking for approval") }
        assertNull("The TV screen already tells the user what to do", rig.model.connectionProblem)
        advanceTimeBy(40_001); runCurrent()
        assertEquals("TV approval timed out. Connect again when the TV is ready.", rig.model.notice)
        assertTrue("A timed-out approval must not retry by itself", rig.settings.getBool("tvReconnectPaused"))
    }

    @Test fun aTvThatNeverAnswersTimesOutAfterFortySecondsAndRetries() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.pairsAutomatically = false
        rig.model.didBecomeActive(); runCurrent()
        advanceTimeBy(40_001)
        assertEquals("The TV connection timed out.", rig.model.notice)
        assertTrue(rig.model.status.startsWith("Reconnecting in"))
    }

    @Test fun aRejectedPairingStopsWithTheTvsReasonAndDoesNotRetry() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.pairsAutomatically = false
        rig.model.didBecomeActive(); runCurrent()
        rig.transport.control.push("""{"id":"register_0","type":"error","error":"403 cancelled"}""")
        runCurrent()
        assertEquals("403 cancelled", rig.model.notice)
        assertEquals("Not connected", rig.model.status)
        advanceTimeBy(120_000); runCurrent()
        assertEquals(1, rig.transport.connectAttempts)
    }

    @Test fun aSavedKeyIsSentOnlyWhenTheCertificateIsAlreadyPinned() = runTest {
        val unpinned = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        unpinned.secrets.values["pairing:$HOST"] = "old-key"
        unpinned.model.didBecomeActive(); runCurrent()
        assertFalse("A key must never be disclosed to an endpoint nobody pinned", unpinned.transport.control.sent.first().contains("old-key"))

        val pinned = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        pinned.secrets.values["pairing:$HOST"] = "old-key"
        pinned.secrets.values["certificate:$HOST"] = "AA:BB:CC"
        pinned.model.didBecomeActive(); runCurrent()
        assertTrue(pinned.transport.control.sent.first().contains("old-key"))
    }

    @Test fun pairAgainNeverFallsBackToTheOldKey() = runTest {
        val rig = connected()
        rig.model.pairAgain(); runCurrent()
        assertFalse(rig.transport.sockets.last { !it.url.contains("/resources/") }.sent.first().contains("\"client-key\""))
    }

    @Test fun pairAgainIsOfferedOnlyAfterTheTvRefusesKeyboardDetection() = runTest {
        val rig = connected()
        assertFalse("A fresh pairing already has every permission, so pairing again would only cost a TV prompt", rig.model.permissionRejected)
        rig.transport.control.push("""{"id":"keyboard-focus","type":"error","error":"denied"}"""); runCurrent()
        assertTrue("A pairing from before keyboard detection needs a way to renew it", rig.model.permissionRejected)
        rig.model.pairAgain(); runCurrent()
        assertFalse("A new pairing holds every permission until the TV refuses one", rig.model.permissionRejected)
    }

    @Test fun aRefusedPowerOffOffersPairAgain() = runTest {
        val rig = connected()
        rig.model.turnOff(); runCurrent()
        val id = rig.transport.control.lastId("system/turnOff")
        rig.transport.control.push("""{"id":"$id","type":"error","error":"401 insufficient permissions"}"""); runCurrent()
        assertTrue("The power-off notice tells the user to pair again, so the row must be there", rig.model.permissionRejected)
    }

    @Test fun aChangedCertificateShowsItsDigestAndDoesNotRetryOrSendAnyKey() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", "02:11:22:33:44:55") })
        rig.secrets.values["certificate:$HOST"] = "11:22"
        rig.secrets.values["pairing:$HOST"] = "old-key"
        rig.model.didBecomeActive(); runCurrent()
        assertEquals("AA:BB:CC", rig.model.certificate)
        assertEquals("TV certificate changed", rig.model.status)
        assertEquals("The TV certificate changed. Verify the TV address before approving it again.", rig.model.notice)
        assertTrue("Nothing was sent, so nothing was disclosed", rig.transport.sockets.isEmpty())
        advanceTimeBy(120_000); runCurrent()
        assertEquals(1, rig.transport.connectAttempts)
        rig.model.performRemoteAction { throw AssertionError("Certificate review is pending") }
        runCurrent()
        assertEquals(CERTIFICATE_CHANGED, rig.model.connectionProblem)
        assertTrue("A press must not wake a TV whose certificate nobody approved", rig.wakes.isEmpty())
    }

    @Test fun approvingTheCertificatePairsAgainAndSavesTheNewPinOnlyAfterPairing() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.secrets.values["certificate:$HOST"] = "11:22"
        rig.transport.pairsAutomatically = false
        rig.model.didBecomeActive(); runCurrent()
        rig.model.approveCertificate(); runCurrent()
        assertEquals("Approving alone must not replace the pin", "11:22", rig.secrets.values["certificate:$HOST"])
        rig.transport.control.push("""{"id":"register_0","type":"registered","payload":{"client-key":"k"}}""")
        runCurrent()
        assertNull(rig.model.certificate)
        assertEquals("AA:BB:CC", rig.secrets.values["certificate:$HOST"])
    }

    @Test fun anUnexpectedPointerAddressFailsPairingWithoutRetrying() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.pairsAutomatically = false
        rig.model.didBecomeActive(); runCurrent()
        rig.transport.control.push("""{"id":"register_0","type":"registered","payload":{"client-key":"k"}}""")
        runCurrent()
        rig.transport.control.push("""{"id":"pointer","type":"response","payload":{"socketPath":"wss://10.9.9.9:3001/x"}}""")
        runCurrent()
        assertEquals("TV returned an unexpected pointer address.", rig.model.notice)
        assertFalse(rig.model.ready)
    }

    @Test fun losingThePointerSocketRetriesTheWholeConnection() = runTest {
        val rig = connected()
        rig.transport.pointer.close()
        runCurrent()
        assertFalse(rig.model.ready)
        assertEquals("Pointer connection ended.", rig.model.notice)
        assertTrue(rig.model.status.startsWith("Reconnecting in"))
    }

    @Test fun disconnectDiscardsAnUnapprovedCertificate() = runTest {
        val model = Rig(backgroundScope).model
        model.certificate = "unapproved"
        model.disconnect()
        assertNull(model.certificate)
        assertFalse(model.ready)
    }

    @Test fun pointerCommandsReachTheTvInOrder() = runTest {
        val rig = connected()
        rig.model.press(com.ihelio.soflick.core.RemoteButton.Back)
        rig.model.sendPointer(com.ihelio.soflick.core.PointerCommand.Click)
        runCurrent()
        assertEquals(listOf("type:button\nname:BACK\n\n", "type:click\n\n"), rig.transport.pointer.sent)
    }

    @Test fun volumeKeysGoThroughTheAudioServiceNotThePointer() = runTest {
        val rig = connected()
        rig.model.press(com.ihelio.soflick.core.RemoteButton.VolumeUp)
        runCurrent()
        assertEquals(1, rig.transport.control.requests("audio/volumeUp").size)
        assertTrue(rig.transport.pointer.sent.isEmpty())
    }
}

class WakeTest {
    private val mac = "02:11:22:33:44:55"

    @Test fun discoveredAdaptersSurviveRelaunchAndOnlyWakeOnButtonPress() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = IOException("asleep") }
        val tv = com.ihelio.soflick.core.TvEndpoint.parse(HOST)
        val wired = "02:11:22:33:44:55"
        val wifi = "02:11:22:33:44:66"
        rig.model.saveDiscoveredWakeAddresses(org.json.JSONObject("""{"wiredInfo":{"macAddress":"$wired"},"wifiInfo":{"macAddress":"$wifi"}}"""), tv)
        rig.model.saveDiscoveredWakeAddresses(org.json.JSONObject("""{"wiredInfo":{"macAddress":"invalid"}}"""), tv)
        val reopened = rig.relaunch(backgroundScope)
        reopened.model.didBecomeActive(); runCurrent()
        assertTrue("Opening the app must not wake the TV", rig.wakes.isEmpty())
        reopened.model.performRemoteAction { throw AssertionError("Wake press should be consumed") }
        runCurrent()
        assertEquals(
            listOf(com.ihelio.soflick.core.WakePacket.parse(wired)!!.data.toList(), com.ihelio.soflick.core.WakePacket.parse(wifi)!!.data.toList()),
            rig.wakes.map { it.second },
        )
        reopened.model.saveDiscoveredWakeAddresses(
            org.json.JSONObject("""{"wiredInfo":{"macAddress":"$wired","state":"disconnected"},"wifiInfo":{"macAddress":"$wifi","state":"connected"}}"""), tv,
        )
        assertEquals(wifi, rig.relaunch(backgroundScope).model.wakeMAC)
    }

    @Test fun automaticDiscoveryRespectsManualOverridesOptOutAndHostChanges() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        val remote = rig.model
        val tv = com.ihelio.soflick.core.TvEndpoint.parse(HOST)
        val info = org.json.JSONObject("""{"wifiInfo":{"macAddress":"02:11:22:33:44:66"}}""")
        remote.wakeMAC = "02:11:22:33:44:55"
        remote.saveDiscoveredWakeAddresses(info, tv)
        assertEquals("02:11:22:33:44:55", remote.wakeMAC)
        remote.wakeMAC = ""
        remote.saveDiscoveredWakeAddresses(info, tv)
        assertEquals("An emptied field turns wake off for good", "", rig.relaunch(backgroundScope).model.wakeMAC)
        remote.useDiscoveredWakeAddresses()
        assertEquals("02:11:22:33:44:66", remote.wakeMAC)
        remote.host = "192.168.1.18"
        remote.saveDiscoveredWakeAddresses(info, tv)
        assertEquals("", remote.wakeMAC)
    }

    @Test fun onlyAnExplicitOfflineRemoteActionWakesAndDoesNotReplay() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.failure = IOException("asleep")
        val remote = rig.model
        remote.wakeMAC = mac
        remote.didBecomeActive(); remote.didEnterBackground(); remote.didBecomeActive()
        runCurrent()
        assertTrue(rig.wakes.isEmpty())
        var commands = 0
        remote.performRemoteAction { commands++ }
        runCurrent()
        assertEquals(listOf(HOST), rig.wakes.map { it.first })
        assertEquals("The press that wakes the TV is consumed, not queued", 0, commands)
        assertEquals("Wake requested. Use the remote once the TV connects.", remote.wakeNotice)
        rig.transport.failure = null
        advanceTimeBy(5_000); runCurrent()
        assertTrue(remote.ready)
        remote.performRemoteAction { commands++ }
        assertEquals(1, commands)
        assertEquals(1, rig.wakes.size)
    }

    @Test fun aWakeThatFinishesAfterDisconnectNeverConnects() = runTest {
        val gate = CompletableDeferred<Unit>()
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", mac) }, wake = { _, _ -> gate.await() })
        rig.transport.failure = IOException("asleep")
        rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { }
        runCurrent()
        val before = rig.transport.connectAttempts
        rig.model.disconnect()
        gate.complete(Unit)
        runCurrent()
        assertEquals("The wake ran off the main thread; the user's Disconnect arrived first and must win", before, rig.transport.connectAttempts)
        assertEquals("", rig.model.wakeNotice)
    }

    @Test fun aFailedWakeShowsTheErrorAndStillAllowsAnotherTry() = runTest {
        var attempts = 0
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", mac) },
            wake = { _, _ -> attempts++; throw RemoteException("Join the same local network as the TV to wake it.") })
        rig.transport.failure = IOException("asleep")
        rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { }; runCurrent()
        assertEquals("Join the same local network as the TV to wake it.", rig.model.wakeNotice)
        rig.model.performRemoteAction { }; runCurrent()
        assertEquals(2, attempts)
    }

    @Test fun savedFavoriteIsAvailableAsAWakeButtonBeforeCatalogDiscovery() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putStringList("favoriteApps.$HOST", listOf("netflix")) })
        rig.transport.failure = IOException("asleep")
        rig.model.wakeMAC = mac
        rig.model.didBecomeActive(); runCurrent()
        assertEquals(listOf("netflix"), rig.model.remoteShortcuts.map { it.id })
        assertTrue("Offline shortcuts cannot stand in for a live TV catalog", rig.model.installedApps.isEmpty())
    }

    @Test fun wakeSettingsFollowTheHostAndRespectDisconnectAndCertificateReview() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) })
        rig.transport.failure = IOException("asleep")
        rig.model.wakeMAC = mac
        val reopened = rig.relaunch(backgroundScope).model
        reopened.didBecomeActive(); runCurrent()
        assertTrue(reopened.remoteControlsEnabled)
        reopened.host = "192.168.1.18"
        assertEquals("", reopened.wakeMAC)
        reopened.performRemoteAction { throw AssertionError("An edited address is not the saved TV") }
        assertEquals(NOT_CONNECTED, reopened.connectionProblem)
        reopened.host = HOST
        reopened.certificate = "changed"
        reopened.performRemoteAction { throw AssertionError("Certificate review is pending") }
        assertEquals(CERTIFICATE_CHANGED, reopened.connectionProblem)
        reopened.disconnect()
        reopened.performRemoteAction { throw AssertionError("Disconnect pauses remote controls") }
        assertEquals(NOT_CONNECTED, reopened.connectionProblem)
        runCurrent()
        assertTrue(rig.wakes.isEmpty())
    }

    @Test fun anInvalidMacCannotWakeAndSaysHowToFixIt() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = IOException("asleep") }
        rig.model.wakeMAC = "not a mac"
        rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { throw AssertionError("The TV is off") }
        runCurrent()
        assertEquals(CANNOT_REACH, rig.model.connectionProblem)
        assertTrue(rig.wakes.isEmpty())
    }
}

private const val CERTIFICATE_CHANGED = "The TV certificate changed. Review it in Connection Settings before reconnecting."
private const val NOT_CONNECTED = "Soflick isn't connected to the TV. Open Connection Settings to connect."
private const val WAKE_UNANSWERED = "Soflick woke the TV but couldn't connect. If the TV's IP address changed, update it in Connection Settings."
private const val CANNOT_REACH = "Soflick can't reach the TV. Turn the TV on, or add its MAC address in Connection Settings so Soflick can wake it."

/**
 * Once a TV is saved the remote never falls back to setup: every press that cannot reach the TV says why
 * and points at Connection Settings, instead of greying the remote out or failing silently.
 */
class ConnectionProblemTest {
    private val mac = "02:11:22:33:44:55"
    private val asleep = IOException("asleep")

    @Test fun aTvCountsAsSetUpOnceConnectSavesItsAddressEvenWhileItIsOff() = runTest {
        val fresh = Rig(backgroundScope).also { it.transport.failure = asleep }
        assertFalse("A first launch has no TV to reconnect to", fresh.model.hasSavedTV)
        fresh.model.connect(); runCurrent()
        assertFalse(fresh.model.ready)
        assertTrue("Turning the TV off must not undo setup", fresh.model.hasSavedTV)
        val reopened = fresh.relaunch(backgroundScope)
        reopened.model.didBecomeActive(); runCurrent()
        assertTrue("Setup survives a relaunch with the TV off", reopened.model.hasSavedTV)
        assertTrue("Demo needs no setup", Rig(backgroundScope, demo = true).model.hasSavedTV)
    }

    @Test fun aPressOnASleepingTvWithNoWakeAddressExplainsInsteadOfDoingNothing() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST) }).also { it.transport.failure = asleep }
        rig.model.didBecomeActive(); runCurrent()
        assertTrue("A saved TV that is off keeps its remote pressable", rig.model.remoteControlsEnabled)
        rig.model.performRemoteAction { throw AssertionError("The TV is off") }
        runCurrent()
        assertEquals(CANNOT_REACH, rig.model.connectionProblem)
        assertTrue(rig.wakes.isEmpty())
        rig.model.dismissConnectionProblem()
        assertNull(rig.model.connectionProblem)
    }

    @Test fun aPressAfterDisconnectPointsBackToConnectionSettingsWithoutWaking() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", mac) })
        rig.model.didBecomeActive(); runCurrent()
        rig.model.disconnect()
        assertTrue(rig.model.remoteControlsEnabled)
        rig.model.performRemoteAction { throw AssertionError("Disconnected") }
        runCurrent()
        assertEquals(NOT_CONNECTED, rig.model.connectionProblem)
        assertTrue("Disconnect means the user opted out of waking the TV", rig.wakes.isEmpty())
    }

    @Test fun aWakeThatNeverConnectsBlamesTheAddressAndStopsWakingUntilTheAppReturns() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", mac) })
        rig.transport.failure = asleep
        rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { throw AssertionError("The press that wakes is consumed") }
        runCurrent()
        assertEquals(1, rig.wakes.size)
        assertNull("A wake is worth a try before blaming anything", rig.model.connectionProblem)
        advanceTimeBy(40_001); runCurrent()
        rig.model.performRemoteAction { throw AssertionError("The TV never connected") }
        runCurrent()
        assertEquals("A TV that moved to a new address never answers a wake sent to the old one", WAKE_UNANSWERED, rig.model.connectionProblem)
        assertEquals("Waking the same address again cannot help", 1, rig.wakes.size)
        rig.model.dismissConnectionProblem()
        rig.model.didEnterBackground(); rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { }
        runCurrent()
        assertNull(rig.model.connectionProblem)
        assertEquals("Returning to the app is a fresh attempt", 2, rig.wakes.size)
    }

    @Test fun aWakeThatConnectsLeavesNoProblemBehind() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", HOST); it.putString("wakeMAC.$HOST", mac) })
        rig.transport.failure = asleep
        rig.model.didBecomeActive(); runCurrent()
        rig.model.performRemoteAction { }
        runCurrent()
        rig.transport.failure = null
        advanceTimeBy(5_000); runCurrent()
        assertTrue(rig.model.ready)
        rig.transport.control.close(); rig.transport.pointer.close()
        rig.transport.failure = asleep
        runCurrent()
        advanceTimeBy(60_000); runCurrent()
        rig.model.performRemoteAction { }
        runCurrent()
        assertNull("The earlier wake was answered, so a later outage gets a fresh wake", rig.model.connectionProblem)
        assertEquals(2, rig.wakes.size)
    }
}
