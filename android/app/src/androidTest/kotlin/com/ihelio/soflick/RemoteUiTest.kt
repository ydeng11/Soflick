package com.ihelio.soflick

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.height
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.cancel
import androidx.compose.ui.test.click
import androidx.compose.ui.test.down
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.moveTo
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.up
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ihelio.soflick.tv.InMemorySecretStore
import com.ihelio.soflick.tv.InMemorySettings
import com.ihelio.soflick.tv.RemoteModel
import com.ihelio.soflick.tv.Settings
import com.ihelio.soflick.tv.TvTransport
import com.ihelio.soflick.ui.SoflickApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.IOException

private fun hasStateDescription(value: String) =
    SemanticsMatcher("state description is $value") { it.config.getOrNull(SemanticsProperties.StateDescription) == value }

/**
 * The UI flows of the iOS RemoteUITests, driven in-process: the screen is composed over a model that has no
 * network (demo mode, or a transport that always fails), so no test opens a socket to any TV.
 */
@RunWith(AndroidJUnit4::class)
class RemoteUiTest {
    @get:Rule val rule = createComposeRule()

    private val scopes = mutableListOf<CoroutineScope>()
    private val wakes = mutableListOf<String>()

    @After fun tearDown() { scopes.forEach { it.cancel() } }

    private val offline = TvTransport { _, _ -> throw IOException("no network in UI tests") }

    private fun model(demo: Boolean, settings: Settings = InMemorySettings()): RemoteModel {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main).also { scopes += it }
        return RemoteModel(demo, settings, InMemorySecretStore(), offline, { tv, _ -> wakes += tv.host }, scope)
    }

    private fun launch(demo: Boolean = true, settings: Settings = InMemorySettings()): RemoteModel {
        val model = model(demo, settings)
        rule.setContent { SoflickApp(model) }
        return model
    }

    private fun notice(text: String) = rule.onNodeWithText(text).assertExists()

    private fun tap(label: String) = rule.onNodeWithContentDescription(label).performClick()

    @Test fun remoteHeaderShowsAppName() {
        launch()
        rule.onNodeWithText("Soflick").assertExists()
    }

    @Test fun demoRemoteAndComposerFlowWithoutNetwork() {
        launch()
        rule.onNodeWithText("Demo • no TV connection").assertExists()
        rule.onNodeWithText("OK").performClick()
        notice("Demo: ENTER")
        tap("BiliTV")
        notice("Demo: BiliTV")
        tap("Keyboard")
        rule.onNodeWithTag("tvKeyboardPanel").assertExists()
        rule.onNodeWithContentDescription("Target app").assertDoesNotExist()
        rule.onNodeWithContentDescription("Send text").assertDoesNotExist()
        rule.onNodeWithContentDescription("Text composer").performTextInput("hello")
        rule.onNodeWithContentDescription("Text composer").performImeAction()
        rule.waitUntil(3_000) { rule.onAllNodesWithText("Demo: text confirmed").fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun touchpadEdgesSendArrowsAndCenterStillClicks() {
        launch()
        val pad = rule.onNodeWithContentDescription("Cursor touchpad")
        for ((x, y, name) in listOf(Triple(0.5f, 0.08f, "UP"), Triple(0.5f, 0.92f, "DOWN"), Triple(0.08f, 0.5f, "LEFT"), Triple(0.92f, 0.5f, "RIGHT"))) {
            pad.performTouchInput { click(Offset(width * x, height * y)) }
            rule.waitUntil(3_000) { rule.onAllNodesWithText("Demo: $name").fetchSemanticsNodes().isNotEmpty() }
        }
        pad.performTouchInput { click(center) }
        notice("Demo: Cursor click")
    }

    @Test fun mediaAndSettingsKeysReachTheTV() {
        launch()
        for ((label, wire) in listOf("Rewind" to "REWIND", "Fast forward" to "FASTFORWARD", "TV settings" to "MENU")) {
            tap(label)
            notice("Demo: $wire")
        }
        rule.onNodeWithText("OK").performClick()
        notice("Demo: ENTER")
    }

    @Test fun touchpadMovesTheCursorWithoutClickingOnLift() {
        launch()
        val pad = rule.onNodeWithContentDescription("Cursor touchpad")
        pad.performTouchInput { click(center) }
        notice("Demo: Cursor click")
        pad.performTouchInput { swipe(center, Offset(center.x + 85f, center.y - 65f), 200) }
        // Lifting after a drag leaves the cursor where it moved; a click would overwrite this notice.
        notice("Demo: Cursor moved")
    }

    @Test fun aTouchTheSystemTakesAwayDoesNotClickTheTV() {
        launch()
        rule.onNodeWithContentDescription("Cursor touchpad").performTouchInput { down(center); cancel() }
        rule.onNodeWithText("Demo: Cursor click").assertDoesNotExist()
    }

    @Test fun scrollStripScrollsTheTVPageNotThePhone() {
        val model = model(demo = true)
        // Too short for the remote, so the phone's own page could scroll if the strip let it.
        rule.setContent { Box(Modifier.height(420.dp)) { SoflickApp(model) } }
        val strip = rule.onNodeWithContentDescription("TV page scroll strip")
        strip.performTouchInput { swipe(center, Offset(center.x, center.y - 120f), 200) }
        notice("Demo: Scroll down")
        val place = strip.getBoundsInRoot()
        strip.performTouchInput { swipe(center, Offset(center.x, center.y - 120f), 200) }
        strip.performTouchInput { click(center) }
        notice("Demo: Scroll down")
        assertEquals("The phone's page stays put", place, strip.getBoundsInRoot())
        strip.performTouchInput { swipe(center, Offset(center.x, center.y + 160f), 200) }
        notice("Demo: Scroll up")
    }

    @Test fun volumeButtonOpensAnExactSliderOnTVSpeakers() {
        launch()
        rule.onNodeWithContentDescription("Volume").assert(hasStateDescription("12"))
        rule.onNodeWithTag("volumeSlider").assertDoesNotExist()
        tap("Volume")
        rule.onNodeWithTag("volumeSlider").assertExists()
        rule.onNodeWithContentDescription("Volume up").assertDoesNotExist()
        rule.onNodeWithTag("volumeSlider").performTouchInput { down(Offset(centerX, bottom - 4f)); moveTo(Offset(centerX, bottom - height * 0.3f)); up() }
        rule.onNodeWithTag("notice").assertTextContains("Demo: Volume", substring = true)
        tap("Mute")
        notice("Demo: Muted")
        rule.onNodeWithContentDescription("Volume").assert(hasStateDescription("Muted"))
        tap("Unmute")
        notice("Demo: Unmuted")
        tap("Close volume")
        rule.waitUntil(2_000) { rule.onAllNodesWithText("Demo: Unmuted").fetchSemanticsNodes().isNotEmpty() }
        rule.onNodeWithTag("volumeSlider").assertDoesNotExist()
        tap("Play/Pause")
        notice("Demo: Pause")
    }

    @Test fun everyTouchOnTheVolumeSliderSetsALevel() {
        val model = launch()
        tap("Volume")
        val slider = rule.onNodeWithTag("volumeSlider")
        for (level in listOf(80, 30, 60)) {
            slider.performTouchInput { down(Offset(centerX, height * (1 - level / 100f))); up() }
            rule.waitForIdle()
            assertEquals("A finished drag must not swallow the next touch", level, model.volume)
        }
    }

    @Test fun receiverPanelOffersHoldableStepsNotASlider() {
        val settings = InMemorySettings().apply { putString("demoSoundOutput", "external_arc") }
        launch(settings = settings)
        tap("Volume")
        rule.onNodeWithContentDescription("Volume up").assertExists()
        rule.onNodeWithTag("volumeSlider").assertDoesNotExist()
        fun level() = rule.onNodeWithTag("notice").fetchSemanticsNode().config[SemanticsProperties.Text].joinToString().split(" ").last().toInt()
        rule.onNodeWithContentDescription("Volume up").performClick()
        assertEquals("One tap sends one step", 39, level())
        rule.onNodeWithContentDescription("Volume down").performClick()
        assertEquals(38, level())
        rule.mainClock.autoAdvance = false
        rule.onNodeWithContentDescription("Volume up").performTouchInput { down(center) }
        rule.mainClock.advanceTimeBy(1_200)
        rule.onNodeWithContentDescription("Volume up").performTouchInput { up() }
        rule.mainClock.autoAdvance = true
        val held = level()
        assertTrue("Holding + keeps raising the volume, got $held", held >= 40)
        tap("Mute")
        notice("Demo: Muted")
    }

    @Test fun powerButtonAsksBeforeTurningOffTheTV() {
        launch()
        tap("Turn off TV")
        rule.onNodeWithText("Turn Off").assertExists()
        rule.onNodeWithText("Cancel").performClick()
        rule.onNodeWithText("Demo: TV off").assertDoesNotExist()
        tap("Turn off TV")
        rule.onNodeWithText("Turn Off").performClick()
        notice("Demo: TV off")
    }

    @Test fun favoriteSelectionReorderingAndRelaunchPersistence() {
        val settings = InMemorySettings()
        val model = launch(settings = settings)
        tap("Edit favorites")
        val before = model.favoriteApps.map { it.id }
        rule.onNodeWithTag("choose-netflix").assertExists().performClick()
        rule.onNodeWithTag("favorite-netflix").assertExists()
        val distance = with(rule.density) { (before.size * 52).dp.toPx() }
        rule.onNodeWithTag("reorder-netflix").performTouchInput { swipe(center, Offset(center.x, center.y - distance - viewConfiguration.touchSlop), 400) }
        rule.waitForIdle()
        val dragged = listOf("netflix") + before
        assertEquals("Dragging the last favorite to the top saves that order", dragged, settings.getStringList("favoriteApps.demo"))
        rule.onNodeWithText("Done").performClick()
        rule.onNodeWithTag("shortcut-netflix").assertExists()
        assertEquals("The order survives a relaunch", dragged, model(demo = true, settings = settings).favoriteApps.map { it.id })
    }

    @Test fun firstLaunchOpensTheConnectionGuide() {
        launch(demo = false)
        rule.onNodeWithText("Connect to TV").assertExists()
        rule.onNodeWithTag("hostField").assertExists()
        rule.onNodeWithText("Done").performClick()
        rule.onNodeWithText("Set up TV connection").assertExists()
    }

    // A saved TV that is off is not a setup problem: the remote stays usable and each press says what is wrong.
    @Test fun disconnectedControlsAndSetupAreHonest() {
        val host = "192.168.254.233"
        val settings = InMemorySettings().apply { putString("tvHost", host); putBool("tvReconnectPaused", true) }
        launch(demo = false, settings = settings)
        rule.onAllNodesWithText("Not connected").onFirst().assertExists()
        rule.onNodeWithText("Connect to TV").assertDoesNotExist()
        rule.onNodeWithText("Set up TV connection").assertDoesNotExist()
        for (label in listOf("Volume", "Play/Pause", "Cursor touchpad")) rule.onNodeWithContentDescription(label).assertIsEnabled()
        rule.onNodeWithText("OK").performClick()
        rule.onNodeWithText("TV not connected").assertExists()
        rule.onNodeWithText("Soflick isn't connected to the TV. Open Connection Settings to connect.").assertExists()
        rule.onNodeWithText("Cancel").performClick()
        rule.onNodeWithText("TV not connected").assertDoesNotExist()
        tap("Volume")
        rule.onNodeWithText("Connection Settings").performClick()
        rule.onNodeWithText("TV not connected").assertDoesNotExist()
        rule.onNodeWithText("Connect to TV").assertExists()
        rule.onNodeWithTag("hostField").assertTextContains(host)
        assertTrue("A paused TV is never woken by a press", wakes.isEmpty())
    }

    @Test fun configuredSleepingTVOffersRemoteControlsAndPowerWakesIt() {
        val host = "192.168.254.237"
        val settings = InMemorySettings().apply { putString("tvHost", host); putString("wakeMAC.$host", "02:00:00:12:34:56") }
        val model = launch(demo = false, settings = settings)
        rule.runOnIdle { model.didBecomeActive() }
        for (label in listOf("Rewind", "Fast forward", "TV settings", "Home", "Back", "Keyboard", "Apps", "Inputs", "Cursor touchpad", "Volume", "Play/Pause")) {
            rule.onNodeWithContentDescription(label).assertIsEnabled()
        }
        rule.onNodeWithContentDescription("Turn off TV").assertDoesNotExist()
        tap("Turn on TV")
        rule.onNodeWithText("Turn Off").assertDoesNotExist()
        rule.waitUntil(3_000) { wakes.isNotEmpty() }
        assertEquals(host, wakes.first())
    }

    @Test fun storedMACIsVisibleAndHelpIsShownOnlyOnRequest() {
        val host = "192.168.254.231"
        val mac = "02:00:00:12:34:56"
        val settings = InMemorySettings().apply {
            putString("tvHost", host); putString("discoveredWakeMACs.$host", "[\"$mac\"]"); putBool("tvReconnectPaused", true)
        }
        launch(demo = false, settings = settings)
        tap("Connection settings")
        rule.onNodeWithTag("macField").assertTextContains(mac)
        rule.onNodeWithText("TV MAC address").assertExists()
        rule.onNodeWithText("TV On With Mobile", substring = true).assertDoesNotExist()
        tap("About TV MAC address")
        rule.onNodeWithText("TV On With Mobile", substring = true).assertExists()
        rule.onNodeWithText("Close help").performClick()
        rule.onNodeWithText("TV On With Mobile", substring = true).assertDoesNotExist()
        rule.onNodeWithTag("macField").assertTextContains(mac)
    }
}
