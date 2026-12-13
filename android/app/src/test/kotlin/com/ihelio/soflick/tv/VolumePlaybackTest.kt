package com.ihelio.soflick.tv

import com.ihelio.soflick.core.PlaybackAction
import com.ihelio.soflick.core.RemoteButton
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VolumeModelTest {
    @Test fun volumeAndMuteStatusFromOldAndNewFirmware() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyVolumeStatus(JSONObject("""{"volume":7,"muted":true}"""))
        assertEquals(7, model.volume)
        assertEquals(true, model.muted)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":21,"muteStatus":false,"maxVolume":100}}"""))
        assertEquals(21, model.volume)
        assertEquals(false, model.muted)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":-1,"muteStatus":false}}"""))
        assertNull("An external speaker without a level shows no level", model.volume)
    }

    @Test fun receiverAudioShowsNoLevelBecauseTheTvDoesNotOwnIt() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":15,"muteStatus":false,"soundOutput":"external_arc"}}"""))
        assertNull("A receiver's level is not the TV's, so none is shown", model.volume)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":15,"muteStatus":false,"soundOutput":"tv_speaker"}}"""))
        assertEquals("TV speakers show their level", 15, model.volume)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":15,"soundOutput":"tv_speaker","adjustVolume":false}}"""))
        assertNull("A TV that says its volume is not adjustable shows no level", model.volume)
    }

    @Test fun aVolumeChangeThatOmitsTheOutputKeepsTheReceiverPanel() = runTest {
        // Change events can carry only volume and mute. Missing soundOutput is not "TV speakers":
        // showing the TV's count would put an exact slider in front of a receiver that ignores it.
        val model = Rig(backgroundScope, demo = true).model
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":15,"muteStatus":false,"soundOutput":"external_arc"}}"""))
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":16,"muteStatus":false}}"""))
        assertNull("Still a receiver until the TV says otherwise", model.volume)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":16,"muteStatus":false,"soundOutput":"tv_speaker"}}"""))
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":17,"muteStatus":false}}"""))
        assertEquals("Back on TV speakers, level-only events update the level", 17, model.volume)
    }

    @Test fun aMuteFlagThatIsTheWrongTypeIsIgnored() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyVolumeStatus(JSONObject("""{"volume":7,"muted":"true"}"""))
        assertEquals("The string \"true\" is not the Boolean true", false, model.muted)
    }

    @Test fun oneTapMuteTogglesAndReportsState() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        assertEquals(false, model.muted)
        model.toggleMute()
        assertEquals(true, model.muted)
        assertEquals("Demo: Muted", model.notice)
        model.toggleMute()
        assertEquals(false, model.muted)
    }

    @Test fun theDemoReceiverStepsInsteadOfShowingALevel() = runTest {
        val rig = Rig(backgroundScope, demo = true, prepare = { it.putString("demoSoundOutput", "external_arc") })
        assertNull(rig.model.volume)
        rig.model.press(RemoteButton.VolumeUp)
        assertEquals("Demo: VOLUMEUP • receiver 39", rig.model.notice)
        rig.model.press(RemoteButton.VolumeDown)
        assertEquals("Demo: VOLUMEDOWN • receiver 38", rig.model.notice)
    }

    @Test fun sliderDragsAreCoalescedToOneRequestPerWindowEndingOnTheLatestLevel() = runTest {
        val rig = connected()
        val model = rig.model
        model.setVolume(10); runCurrent()
        assertEquals(1, rig.transport.control.requests("audio/setVolume").size)
        model.setVolume(20); model.setVolume(30); model.setVolume(40)
        runCurrent()
        assertEquals("The TV must not get a backlog while a request is in its window", 1, rig.transport.control.requests("audio/setVolume").size)
        assertEquals("The thumb shows the finger, not the TV's echo", 40, model.volume)
        model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":5}}"""))
        assertEquals("An echo must not pull the thumb back mid-drag", 40, model.volume)
        advanceTimeBy(121); runCurrent()
        val levels = rig.transport.control.requests("audio/setVolume").map { it.getJSONObject("payload").getInt("volume") }
        assertEquals(listOf(10, 40), levels)
    }

    @Test fun levelsAreClampedToTheTvRange() = runTest {
        val rig = connected()
        rig.model.setVolume(250); runCurrent()
        assertEquals(100, rig.transport.control.requests("audio/setVolume").last().getJSONObject("payload").getInt("volume"))
    }

    @Test fun muteRollsBackWhenTheTvConnectionCannotCarryIt() = runTest {
        val rig = connected()
        rig.model.applyVolumeStatus(JSONObject("""{"volumeStatus":{"volume":10,"muteStatus":false}}"""))
        rig.transport.control.closed = true
        rig.model.toggleMute()
        assertEquals("The button answers at once", true, rig.model.muted)
        runCurrent()
        assertEquals("The UI must not claim a mute the TV never got", false, rig.model.muted)
        assertEquals("Mute could not be sent.", rig.model.notice)
    }

    @Test fun aTvThatRejectsTheVolumeChangeSaysSo() = runTest {
        val rig = connected()
        rig.model.setVolume(30); runCurrent()
        rig.transport.control.reply(rig.transport.control.lastId("audio/setVolume"), """{"returnValue":false}""")
        runCurrent()
        assertEquals("The TV rejected the volume change.", rig.model.notice)
    }
}

class PlaybackModelTest {
    @Test fun demoPlayPauseAlternates() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.togglePlayback()
        assertEquals("Demo: Pause", model.notice)
        model.togglePlayback()
        assertEquals("Demo: Play", model.notice)
    }

    @Test fun aReportedStateTogglesTheForegroundPlayer() = runTest {
        val rig = connected()
        rig.model.applyForegroundApp(JSONObject("""{"appId":"netflix"}"""))
        rig.model.togglePlayback(); runCurrent()
        assertTrue(rig.model.playbackBusy)
        rig.transport.control.reply(rig.transport.control.lastId("media/getForegroundAppInfo"), """{"returnValue":true,"foregroundAppInfo":[{"appId":"netflix","playState":"playing"}]}""")
        runCurrent()
        assertEquals(1, rig.transport.control.requests("media.controls/pause").size)
        assertFalse(rig.model.choosePlayback)
    }

    @Test fun anUnreportedStateAsksTheUserAndTheChoiceCanBeDismissed() = runTest {
        val rig = connected()
        rig.model.togglePlayback(); runCurrent()
        rig.transport.control.reply(rig.transport.control.lastId("media/getForegroundAppInfo"), """{"returnValue":true,"foregroundAppInfo":[]}""")
        runCurrent()
        assertTrue(rig.model.choosePlayback)
        rig.model.dismissPlaybackChoice()
        assertFalse("The dialog follows this flag, which Compose will not re-fire for an equal value", rig.model.choosePlayback)
        rig.model.togglePlayback(); runCurrent()
        rig.transport.control.reply(rig.transport.control.lastId("media/getForegroundAppInfo"), """{"returnValue":true,"foregroundAppInfo":[]}""")
        runCurrent()
        assertTrue("A second unreported answer must ask again", rig.model.choosePlayback)
    }

    @Test fun silenceForFourSecondsAsksTheUserToChoose() = runTest {
        val rig = connected()
        rig.model.togglePlayback(); runCurrent()
        advanceTimeBy(4_001); runCurrent()
        assertTrue(rig.model.choosePlayback)
        assertFalse(rig.model.playbackBusy)
    }

    @Test fun anExplicitPlayThatIsNotConfirmedSaysSo() = runTest {
        val rig = connected()
        rig.model.setPlayback(PlaybackAction.Play); runCurrent()
        assertEquals(1, rig.transport.control.requests("media.controls/play").size)
        advanceTimeBy(4_001); runCurrent()
        assertEquals("Playback was not confirmed. Check the TV before trying again.", rig.model.notice)
    }

    @Test fun aSecondPressWhileOneIsPendingIsIgnored() = runTest {
        val rig = connected()
        rig.model.togglePlayback(); runCurrent()
        rig.model.togglePlayback(); runCurrent()
        assertEquals(1, rig.transport.control.requests("media/getForegroundAppInfo").size)
    }
}
