import XCTest
@testable import RemoteCore

final class AppLibraryTests: XCTestCase {
    private let netflix = InstalledApp(id: "netflix", title: "Netflix")
    private let custom = InstalledApp(id: "org.example.cinema", title: "我的影院")
    private let youtube = InstalledApp(id: "youtube.leanback.v4", title: "YouTube")

    func testDiscoveryUsesTVTitlesAndAcceptsAppsOutsideTheKnownAdapters() throws {
        let apps = try InstalledApp.decodeCatalog(["apps": [
            ["id": custom.id, "title": custom.title],
            ["id": youtube.id, "title": "YouTube"],
            ["id": "netflix", "title": "Netflix"],
            ["id": "netflix", "title": "Duplicate"],
            ["id": "", "title": "Not launchable"],
            ["id": "org.example.untitled"]
        ]])
        XCTAssertEqual(Set(apps.map(\.id)), Set([custom.id, youtube.id, netflix.id, "org.example.untitled"]))
        XCTAssertEqual(apps.first { $0.id == youtube.id }?.title, "YouTube", "The TV name must replace the old hardcoded AdFree label")
        XCTAssertEqual(apps.first { $0.id == custom.id }?.title, "我的影院")
        XCTAssertEqual(apps.first { $0.id == netflix.id }?.title, "Netflix")
    }
    func testInvalidOrDeniedCatalogCannotMasqueradeAsAnEmptySuccessfulList() {
        for payload: [String: Any] in [[:], ["apps": "bad"], ["returnValue": false, "apps": []]] {
            XCTAssertThrowsError(try InstalledApp.decodeCatalog(payload))
        }
    }
    func testInputLaunchersCannotAppearAsAppsOrFavoritesEvenWithCustomTitles() throws {
        let apps = try InstalledApp.decodeCatalog(["apps": [
            ["id": "com.webos.app.hdmi1", "title": "Game console"],
            ["id": "com.webos.app.externalinput.av1", "title": "Video player"],
            ["id": "org.example.hdmihelper", "title": "HDMI Helper"],
            ["id": "netflix", "title": "Netflix"]
        ]])
        XCTAssertEqual(Set(apps.map(\.id)), Set(["netflix", "org.example.hdmihelper"]), "Classification must use TV launcher IDs, never guess from display names")
        var library = AppLibrary(favoriteIDs: ["com.webos.app.hdmi1", "netflix"])
        library.replaceApps(apps)
        XCTAssertEqual(library.favoriteIDs, ["netflix"])
    }
    func testAppSearchMatchesNamesAndIDsWithoutChangingFavorites() {
        let library = AppLibrary(apps: [netflix, custom, youtube], favoriteIDs: [netflix.id])
        XCTAssertEqual(library.search(" NETFLIX ").map(\.id), [netflix.id])
        XCTAssertEqual(library.search("影院").map(\.id), [custom.id])
        XCTAssertEqual(library.search("org.example").map(\.id), [custom.id])
        XCTAssertTrue(library.search("absent").isEmpty)
        XCTAssertEqual(library.search(" "), library.apps)
        XCTAssertEqual(library.favoriteIDs, [netflix.id])
    }
    func testExternalInputCatalogUsesInputIDsAndKeepsDisconnectedPortsSelectable() throws {
        let inputs = try TVInput.decodeCatalog(["devices": [
            ["id": "HDMI_1", "label": "Game console", "connected": true, "appId": "com.webos.app.hdmi1"],
            ["id": "HDMI_2", "label": "HDMI 2", "connected": false],
            ["id": "HDMI_1", "label": "Duplicate"], ["id": "", "label": "Invalid"]
        ]])
        XCTAssertEqual(inputs.map(\.id), ["HDMI_1", "HDMI_2"])
        XCTAssertEqual(inputs.map(\.title), ["Game console", "HDMI 2"])
        XCTAssertFalse(inputs[1].connected)
        XCTAssertThrowsError(try TVInput.decodeCatalog(["returnValue": false, "devices": []]))
    }
    func testDiscoveryDoesNotChooseFavoritesForANewTV() {
        var library = AppLibrary()
        library.replaceApps([netflix, custom])
        XCTAssertEqual(library.apps.count, 2)
        XCTAssertTrue(library.favorites.isEmpty)
    }
    func testOnlyInstalledAppsCanBeChosenAndRepeatedSelectionDoesNotDuplicate() {
        var library = AppLibrary(apps: [netflix, custom])
        library.setFavorite(netflix.id, selected: true)
        library.setFavorite(netflix.id, selected: true)
        library.setFavorite("missing", selected: true)
        XCTAssertEqual(library.favoriteIDs, [netflix.id])
        library.setFavorite(netflix.id, selected: false)
        XCTAssertTrue(library.favorites.isEmpty)
    }
    func testRefreshRemovesUninstalledFavoritesAndUsesUpdatedTVNames() {
        var library = AppLibrary(apps: [netflix, custom, youtube], favoriteIDs: [custom.id, netflix.id, youtube.id])
        library.replaceApps([InstalledApp(id: youtube.id, title: "YouTube TV"), custom])
        XCTAssertEqual(library.favoriteIDs, [custom.id, youtube.id])
        XCTAssertEqual(library.favorites.map(\.title), [custom.title, "YouTube TV"])
    }
    func testReorderingPreservesTheUsersOrderRatherThanCatalogSortOrder() {
        var library = AppLibrary(apps: [netflix, custom, youtube], favoriteIDs: [netflix.id, custom.id, youtube.id])
        library.moveFavorites(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(library.favoriteIDs, [youtube.id, netflix.id, custom.id])
        library.moveFavorites(fromOffsets: IndexSet([0, 1]), toOffset: 3)
        XCTAssertEqual(library.favoriteIDs, [custom.id, youtube.id, netflix.id])
        library.moveFavorites(fromOffsets: IndexSet(integer: 99), toOffset: 0)
        XCTAssertEqual(library.favoriteIDs, [custom.id, youtube.id, netflix.id])
    }
    func testSavedIDsAreUniqueAndCanWaitForTheFirstCatalog() {
        var library = AppLibrary(favoriteIDs: [custom.id, custom.id, "", netflix.id])
        XCTAssertEqual(library.favoriteIDs, [custom.id, netflix.id])
        XCTAssertTrue(library.favorites.isEmpty)
        library.replaceApps([netflix, custom])
        XCTAssertEqual(library.favorites.map(\.id), [custom.id, netflix.id])
    }
}
