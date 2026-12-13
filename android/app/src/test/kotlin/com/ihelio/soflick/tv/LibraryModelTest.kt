package com.ihelio.soflick.tv

import com.ihelio.soflick.core.InstalledApp
import com.ihelio.soflick.core.TvApp
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LibraryModelTest {
    @Test fun favoriteSelectionAndOrderSurviveRelaunchInOfflinePreview() = runTest {
        val rig = Rig(backgroundScope, demo = true)
        val model = rig.model
        model.setFavorite("netflix", true)
        model.moveFavorites(setOf(model.favoriteApps.size - 1), 0)
        model.setFavorite(TvApp.YouTube.id, false)
        val reopened = rig.relaunch(backgroundScope).model
        assertEquals("netflix", reopened.favoriteApps.first().id)
        assertFalse(reopened.favoriteApps.any { it.id == TvApp.YouTube.id })
    }

    @Test fun demoStartsOnTheSampleCatalogWithEveryKnownAppAsFavorite() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        assertEquals(listOf("BiliTV", "Jellyfin", "Netflix", "Nuvio", "Wren", "YouTube AdFree"), model.installedApps.map { it.title })
        assertEquals(TvApp.entries.map { it.id }.toSet(), model.favoriteApps.map { it.id }.toSet())
        assertEquals("Demo • no TV connection", model.status)
        assertTrue(model.ready)
        assertEquals(12, model.volume)
    }

    @Test fun eachTvHasItsOwnSelectionAndRefreshPrunesOnlyRemovedApps() = runTest {
        val rig = Rig(backgroundScope, prepare = {
            it.putString("tvHost", "10.0.0.8")
            it.putStringList("favoriteApps.10.0.0.8", listOf("custom", "netflix"))
            it.putStringList("favoriteApps.10.0.0.7", listOf("youtube.leanback.v4"))
        })
        val model = rig.model
        model.applyDiscoveredApps(JSONObject("""{"apps":[{"id":"custom","title":"Custom TV Name"},{"id":"netflix","title":"Netflix"}]}"""))
        assertEquals(listOf("custom", "netflix"), model.favoriteApps.map { it.id })
        model.applyDiscoveredApps(JSONObject("""{"apps":[{"id":"netflix","title":"Netflix TV"}]}"""))
        assertEquals(listOf("Netflix TV"), model.favoriteApps.map { it.title })
        assertEquals(listOf("netflix"), rig.settings.getStringList("favoriteApps.10.0.0.8"))
        assertEquals(listOf("youtube.leanback.v4"), rig.settings.getStringList("favoriteApps.10.0.0.7"))
    }

    @Test fun malformedRefreshKeepsFavoritesAndReportsAnActionableError() = runTest {
        val rig = Rig(backgroundScope, prepare = { it.putString("tvHost", "10.0.0.8"); it.putStringList("favoriteApps.10.0.0.8", listOf("netflix")) })
        val model = rig.model
        model.applyDiscoveredApps(JSONObject("""{"apps":[{"id":"netflix","title":"Netflix"}]}"""))
        model.applyDiscoveredApps(JSONObject("""{"unexpected":true}"""))
        assertNotNull(model.appsError)
        assertEquals(listOf("netflix"), model.favoriteApps.map { it.id })
        assertEquals(listOf("netflix"), rig.settings.getStringList("favoriteApps.10.0.0.8"))
    }

    @Test fun discoveryAndLaunchingAreIndependentOfTextAdapterSupport() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyDiscoveredApps(JSONObject("""{"apps":[{"id":"org.example.cinema","title":"Cinema"}]}"""))
        model.launch(InstalledApp("org.example.cinema", "Cinema"))
        assertEquals("Demo: Cinema", model.notice)
        assertNull(TvApp.byId("org.example.cinema"))
    }

    @Test fun launchingAnAppTheCatalogDoesNotListAsksForARefresh() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.launch(InstalledApp("gone", "Gone"))
        assertEquals("Refresh apps before launching this app.", model.notice)
    }

    @Test fun inputMetadataSeparatesAnUnknownLauncherRegardlessOfResponseOrder() = runTest {
        val apps = JSONObject("""{"apps":[{"id":"com.vendor.input","title":"Console"},{"id":"netflix","title":"Netflix"}]}""")
        val inputs = JSONObject("""{"devices":[{"id":"HDMI_1","label":"Console","appId":"com.vendor.input"}]}""")
        for (inputFirst in listOf(true, false)) {
            val model = Rig(backgroundScope, prepare = {
                it.putString("tvHost", "10.0.0.8"); it.putStringList("favoriteApps.10.0.0.8", listOf("com.vendor.input", "netflix"))
            }).model
            if (inputFirst) model.applyDiscoveredInputs(inputs)
            model.applyDiscoveredApps(apps)
            if (!inputFirst) model.applyDiscoveredInputs(inputs)
            assertEquals(listOf("netflix"), model.installedApps.map { it.id })
            assertEquals(listOf("netflix"), model.favoriteApps.map { it.id })
            assertEquals("Console", model.inputs.first().title)
        }
    }

    @Test fun failedInputRefreshPreservesTheKnownPortsAndAppFavorites() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.applyDiscoveredInputs(JSONObject("""{"devices":[{"id":"HDMI_1","label":"Console","connected":true}]}"""))
        val favorites = model.favoriteApps
        model.applyDiscoveredInputs(JSONObject("""{"returnValue":false}"""))
        assertNotNull(model.inputsError)
        assertEquals(listOf("HDMI_1"), model.inputs.map { it.id })
        assertEquals(favorites, model.favoriteApps)
    }

    @Test fun inTheDemoAnInputSwitchAnnouncesItselfAndClosesTyping() = runTest {
        val model = Rig(backgroundScope, demo = true).model
        model.keyboard.applyStatus(JSONObject("""{"currentWidget":{"focus":true}}"""))
        model.switchInput(model.inputs.first())
        assertEquals("Demo: HDMI 1", model.notice)
        assertNull("Switching input leaves the field the keyboard was typing into", model.keyboard.session)
    }

    @Test fun anAppListFromTheTvReplacesTheLibraryAndStopsTheSpinner() = runTest {
        val rig = connected()
        val model = rig.model
        assertTrue("Connecting asks for the app list", model.appsLoading)
        val id = rig.transport.control.lastId("applicationManager/listApps")
        rig.transport.control.reply(id, """{"returnValue":true,"apps":[{"id":"netflix","title":"Netflix"}]}""")
        testScheduler.runCurrent()
        assertFalse(model.appsLoading)
        assertEquals(listOf("netflix"), model.installedApps.map { it.id })
    }

    @Test fun anAppListThatNeverArrivesTimesOutAfterEightSeconds() = runTest {
        val model = connected().model
        testScheduler.advanceTimeBy(8_001)
        testScheduler.runCurrent()
        assertFalse(model.appsLoading)
        assertEquals("The app list timed out. Try Refresh.", model.appsError)
    }
}
