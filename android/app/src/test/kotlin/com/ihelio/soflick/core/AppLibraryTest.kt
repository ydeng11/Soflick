package com.ihelio.soflick.core

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class AppLibraryTest {
    private val netflix = InstalledApp("netflix", "Netflix")
    private val custom = InstalledApp("org.example.cinema", "我的影院")
    private val youtube = InstalledApp("youtube.leanback.v4", "YouTube")

    @Test fun discoveryUsesTvTitlesAndAcceptsAppsOutsideTheKnownAdapters() {
        val apps = InstalledApp.decodeCatalog(JSONObject("""{"apps":[
            {"id":"${custom.id}","title":"${custom.title}"},
            {"id":"${youtube.id}","title":"YouTube"},
            {"id":"netflix","title":"Netflix"},
            {"id":"netflix","title":"Duplicate"},
            {"id":"","title":"Not launchable"},
            {"id":"org.example.untitled"}]}"""))
        assertEquals(setOf(custom.id, youtube.id, netflix.id, "org.example.untitled"), apps.map { it.id }.toSet())
        assertEquals("The TV name must replace the old hardcoded AdFree label", "YouTube", apps.first { it.id == youtube.id }.title)
        assertEquals("我的影院", apps.first { it.id == custom.id }.title)
        assertEquals("Netflix", apps.first { it.id == netflix.id }.title)
    }

    @Test fun invalidOrDeniedCatalogCannotMasqueradeAsAnEmptySuccessfulList() {
        for (payload in listOf("{}", """{"apps":"bad"}""", """{"returnValue":false,"apps":[]}""")) {
            try { InstalledApp.decodeCatalog(JSONObject(payload)); fail(payload) } catch (e: RemoteException) {}
        }
    }

    @Test fun inputLaunchersCannotAppearAsAppsOrFavoritesEvenWithCustomTitles() {
        val apps = InstalledApp.decodeCatalog(JSONObject("""{"apps":[
            {"id":"com.webos.app.hdmi1","title":"Game console"},
            {"id":"com.webos.app.externalinput.av1","title":"Video player"},
            {"id":"org.example.hdmihelper","title":"HDMI Helper"},
            {"id":"netflix","title":"Netflix"}]}"""))
        assertEquals("Classification must use TV launcher IDs, never guess from display names", setOf("netflix", "org.example.hdmihelper"), apps.map { it.id }.toSet())
        val library = AppLibrary(favoriteIDs = listOf("com.webos.app.hdmi1", "netflix")).replaceApps(apps)
        assertEquals(listOf("netflix"), library.favoriteIDs)
    }

    @Test fun searchMatchesNamesAndIdsWithoutChangingFavorites() {
        val library = AppLibrary(listOf(netflix, custom, youtube), listOf(netflix.id))
        assertEquals(listOf(netflix.id), library.search(" NETFLIX ").map { it.id })
        assertEquals(listOf(custom.id), library.search("影院").map { it.id })
        assertEquals(listOf(custom.id), library.search("org.example").map { it.id })
        assertTrue(library.search("absent").isEmpty())
        assertEquals(library.apps, library.search(" "))
        assertEquals(listOf(netflix.id), library.favoriteIDs)
    }

    @Test fun searchIgnoresCaseAndDiacriticsSoAnAccentOnTheTvDoesNotHideAnApp() {
        val library = AppLibrary(listOf(InstalledApp("a", "Café Télé"), InstalledApp("b", "Other")))
        assertEquals(listOf("a"), library.search("cafe tele").map { it.id })
        assertEquals(listOf("a"), library.search("CAFÉ").map { it.id })
    }

    @Test fun catalogSortsNumbersNaturallyAndIgnoresCase() {
        val apps = InstalledApp.decodeCatalog(JSONObject("""{"apps":[
            {"id":"1","title":"App 10"},{"id":"2","title":"app 2"},{"id":"3","title":"Émile"},{"id":"4","title":"Zed"},{"id":"5","title":"App 1"}]}"""))
        assertEquals(listOf("App 1", "app 2", "App 10", "Émile", "Zed"), apps.map { it.title })
    }

    @Test fun externalInputCatalogUsesInputIdsAndKeepsDisconnectedPortsSelectable() {
        val inputs = TvInput.decodeCatalog(JSONObject("""{"devices":[
            {"id":"HDMI_1","label":"Game console","connected":true,"appId":"com.webos.app.hdmi1"},
            {"id":"HDMI_2","label":"HDMI 2","connected":false},
            {"id":"HDMI_1","label":"Duplicate"},{"id":"","label":"Invalid"}]}"""))
        assertEquals(listOf("HDMI_1", "HDMI_2"), inputs.map { it.id })
        assertEquals(listOf("Game console", "HDMI 2"), inputs.map { it.title })
        assertFalse(inputs[1].connected)
        try { TvInput.decodeCatalog(JSONObject("""{"returnValue":false,"devices":[]}""")); fail() } catch (e: RemoteException) {}
    }

    @Test fun discoveryDoesNotChooseFavoritesForANewTv() {
        val library = AppLibrary().replaceApps(listOf(netflix, custom))
        assertEquals(2, library.apps.size)
        assertTrue(library.favorites.isEmpty())
    }

    @Test fun onlyInstalledAppsCanBeChosenAndRepeatedSelectionDoesNotDuplicate() {
        var library = AppLibrary(listOf(netflix, custom))
        library = library.setFavorite(netflix.id, true).setFavorite(netflix.id, true).setFavorite("missing", true)
        assertEquals(listOf(netflix.id), library.favoriteIDs)
        assertTrue(library.setFavorite(netflix.id, false).favorites.isEmpty())
    }

    @Test fun refreshRemovesUninstalledFavoritesAndUsesUpdatedTvNames() {
        val library = AppLibrary(listOf(netflix, custom, youtube), listOf(custom.id, netflix.id, youtube.id))
            .replaceApps(listOf(InstalledApp(youtube.id, "YouTube TV"), custom))
        assertEquals(listOf(custom.id, youtube.id), library.favoriteIDs)
        assertEquals(listOf(custom.title, "YouTube TV"), library.favorites.map { it.title })
    }

    @Test fun reorderingPreservesTheUsersOrderRatherThanCatalogSortOrder() {
        var library = AppLibrary(listOf(netflix, custom, youtube), listOf(netflix.id, custom.id, youtube.id))
        library = library.moveFavorites(setOf(2), 0)
        assertEquals(listOf(youtube.id, netflix.id, custom.id), library.favoriteIDs)
        library = library.moveFavorites(setOf(0, 1), 3)
        assertEquals(listOf(custom.id, youtube.id, netflix.id), library.favoriteIDs)
        library = library.moveFavorites(setOf(99), 0)
        assertEquals(listOf(custom.id, youtube.id, netflix.id), library.favoriteIDs)
    }

    @Test fun savedIdsAreUniqueAndCanWaitForTheFirstCatalog() {
        var library = AppLibrary(favoriteIDs = listOf(custom.id, custom.id, "", netflix.id))
        assertEquals(listOf(custom.id, netflix.id), library.favoriteIDs)
        assertTrue(library.favorites.isEmpty())
        library = library.replaceApps(listOf(netflix, custom))
        assertEquals(listOf(custom.id, netflix.id), library.favorites.map { it.id })
    }
}

class StringListsTest {
    @Test fun orderAndSpecialCharactersSurviveARoundTrip() {
        val list = listOf("b", "a", "中\"文", "c/d")
        assertEquals("Favourite order is the user's, so it cannot go through a set", list, StringLists.decode(StringLists.encode(list)))
    }

    @Test fun aListWithAnythingButStringsIsUnreadable() {
        assertEquals(null, StringLists.decode("""["a",1]"""))
        assertEquals(null, StringLists.decode("nonsense"))
        assertEquals(null, StringLists.decode(null))
        assertEquals(emptyList<String>(), StringLists.decode("[]"))
    }
}
