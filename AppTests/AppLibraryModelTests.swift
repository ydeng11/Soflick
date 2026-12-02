import XCTest
@testable import WebOSRemote

@MainActor final class AppLibraryModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!
    override func setUp() async throws {
        suite = "webos-favorites-tests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testFavoriteSelectionAndOrderSurviveRelaunchInOfflinePreview() {
        let model = RemoteModel(demo: true, defaults: defaults)
        model.setFavorite("netflix", selected: true)
        model.moveFavorites(fromOffsets: IndexSet(integer: model.favoriteApps.count - 1), toOffset: 0)
        model.setFavorite(TVApp.youTube.rawValue, selected: false)
        let reopened = RemoteModel(demo: true, defaults: defaults)
        XCTAssertEqual(reopened.favoriteApps.first?.id, "netflix")
        XCTAssertFalse(reopened.favoriteApps.contains { $0.id == TVApp.youTube.rawValue })
    }
    func testEachTVHasItsOwnSelectionAndRefreshPrunesOnlyRemovedApps() {
        defaults.set("10.0.0.8", forKey: "tvHost")
        defaults.set(["custom", "netflix"], forKey: "favoriteApps.10.0.0.8")
        defaults.set(["youtube.leanback.v4"], forKey: "favoriteApps.10.0.0.7")
        let model = RemoteModel(demo: false, defaults: defaults)
        model.applyDiscoveredApps(["apps": [["id":"custom", "title":"Custom TV Name"], ["id":"netflix", "title":"Netflix"]]])
        XCTAssertEqual(model.favoriteApps.map(\.id), ["custom", "netflix"])
        model.applyDiscoveredApps(["apps": [["id":"netflix", "title":"Netflix TV"]]])
        XCTAssertEqual(model.favoriteApps.map(\.title), ["Netflix TV"])
        XCTAssertEqual(defaults.stringArray(forKey: "favoriteApps.10.0.0.8"), ["netflix"])
        XCTAssertEqual(defaults.stringArray(forKey: "favoriteApps.10.0.0.7"), ["youtube.leanback.v4"])
    }
    func testMalformedRefreshKeepsFavoritesAndReportsAnActionableError() {
        defaults.set("10.0.0.8", forKey: "tvHost")
        defaults.set(["netflix"], forKey: "favoriteApps.10.0.0.8")
        let model = RemoteModel(demo: false, defaults: defaults)
        model.applyDiscoveredApps(["apps": [["id":"netflix", "title":"Netflix"]]])
        model.applyDiscoveredApps(["unexpected": true])
        XCTAssertNotNil(model.appsError)
        XCTAssertEqual(model.favoriteApps.map(\.id), ["netflix"])
        XCTAssertEqual(defaults.stringArray(forKey: "favoriteApps.10.0.0.8"), ["netflix"])
    }
    func testDiscoveryAndLaunchingAreIndependentOfTextAdapterSupport() {
        let model = RemoteModel(demo: true, defaults: defaults)
        model.applyDiscoveredApps(["apps": [["id":"org.example.cinema", "title":"Cinema"]]])
        model.launch(InstalledApp(id: "org.example.cinema", title: "Cinema"))
        XCTAssertEqual(model.notice, "Demo: Cinema")
        XCTAssertNil(TVApp(rawValue: "org.example.cinema"))
    }
    func testInputMetadataSeparatesAnUnknownLauncherRegardlessOfResponseOrder() {
        defaults.set("10.0.0.8", forKey: "tvHost")
        let apps: [String: Any] = ["apps": [["id":"com.vendor.input", "title":"Console"], ["id":"netflix", "title":"Netflix"]]]
        let inputs: [String: Any] = ["devices": [["id":"HDMI_1", "label":"Console", "appId":"com.vendor.input"]]]
        for inputFirst in [true, false] {
            defaults.set(["com.vendor.input", "netflix"], forKey: "favoriteApps.10.0.0.8")
            let model = RemoteModel(demo: false, defaults: defaults)
            if inputFirst { model.applyDiscoveredInputs(inputs) }
            model.applyDiscoveredApps(apps)
            if !inputFirst { model.applyDiscoveredInputs(inputs) }
            XCTAssertEqual(model.installedApps.map(\.id), ["netflix"])
            XCTAssertEqual(model.favoriteApps.map(\.id), ["netflix"])
            XCTAssertEqual(model.inputs.first?.title, "Console")
        }
    }
    func testFailedInputRefreshPreservesTheKnownPortsAndAppFavorites() {
        let model = RemoteModel(demo: true, defaults: defaults)
        model.applyDiscoveredInputs(["devices": [["id":"HDMI_1", "label":"Console", "connected":true]]])
        let favorites = model.favoriteApps
        model.applyDiscoveredInputs(["returnValue":false])
        XCTAssertNotNil(model.inputsError)
        XCTAssertEqual(model.inputs.map(\.id), ["HDMI_1"])
        XCTAssertEqual(model.favoriteApps, favorites)
    }
}
