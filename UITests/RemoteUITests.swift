import XCTest
final class RemoteUITests: XCTestCase {
    func testRemoteHeaderShowsAppName() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Soflick"].exists,
                      "The remote header must identify the app instead of assuming a TV location")
    }
    func testDemoRemoteAndChineseComposerFlowWithoutNetwork() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Demo • no TV connection"].exists)
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Demo: ENTER"].exists)
        app.buttons["BiliTV"].tap()
        XCTAssertTrue(app.staticTexts["Demo: BiliTV"].exists)
        app.buttons["Keyboard"].tap()
        XCTAssertTrue(app.otherElements["tvKeyboardPanel"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Target app"].exists)
        XCTAssertFalse(app.buttons["Send text"].exists)
        let editor = app.textFields["Text composer"]
        editor.tap()
        editor.typeText("hello")
        app.keyboards.buttons["Go"].tap()
        XCTAssertTrue(app.staticTexts["Demo: text confirmed"].waitForExistence(timeout: 3))
    }
    func testFavoriteSelectionReorderingAndRelaunchPersistence() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        app.buttons["Edit favorites"].tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 3))
        for id in ["youtube.leanback.v4", "com.biliwebos.app", "org.sostk.wpebrowser", "space.nuvio.webos", "org.jellyfin.webos", "netflix"] {
            let choice = app.buttons["choose-" + id]
            for _ in 0..<5 { if choice.isHittable { break }; app.swipeUp() }
            if choice.value as? String == "Favorite" { choice.tap() }
        }
        for id in ["com.biliwebos.app", "netflix"] {
            let choice = app.buttons["choose-" + id]
            for _ in 0..<5 { if choice.isHittable { break }; app.swipeDown() }
            choice.tap()
            XCTAssertEqual(choice.value as? String, "Favorite")
        }
        let handle = app.buttons["Reorder Netflix"]
        for _ in 0..<5 { if handle.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(handle.waitForExistence(timeout: 3))
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let firstFavorite = app.staticTexts["favorite-com.biliwebos.app"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        start.press(forDuration: 0.5, thenDragTo: firstFavorite)
        app.buttons["Done"].tap()
        let netflix = app.buttons["shortcut-netflix"]
        let bili = app.buttons["shortcut-com.biliwebos.app"]
        XCTAssertTrue(netflix.waitForExistence(timeout: 3))
        XCTAssertLessThan(netflix.frame.minX, bili.frame.minX)
        app.terminate()
        app.launch()
        XCTAssertTrue(netflix.waitForExistence(timeout: 3))
        XCTAssertLessThan(netflix.frame.minX, bili.frame.minX, "Favorite order must survive a normal relaunch")
        netflix.tap()
        XCTAssertTrue(app.staticTexts["Demo: Netflix"].exists, "Discovered apps outside the text adapter list must launch")
    }
    func testTouchpadSwipesMoveFocusInAllDirectionsAndPreserveOK() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        app.buttons["OK"].tap() // Keep the feedback row present before measuring the pad.
        XCTAssertTrue(app.staticTexts["Demo: ENTER"].waitForExistence(timeout: 2))
        for (dx, dy, expected) in [(110.0, 0.0, "RIGHT"), (-110.0, 0.0, "LEFT"), (0.0, -110.0, "UP"), (0.0, 110.0, "DOWN")] {
            let before = app.buttons["OK"].frame
            let start = app.buttons["OK"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
            XCTAssertTrue(app.staticTexts["Demo: \(expected)"].waitForExistence(timeout: 2), "Swipe must move focus without scrolling the remote away")
            XCTAssertEqual(app.buttons["OK"].frame.minY, before.minY, accuracy: 2, "Touchpad swipes must not scroll the page")
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Swipe \(expected)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        app.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Demo: ENTER"].exists, "Navigation gestures must preserve tap-to-select")
    }
    func testDisconnectedControlsAndSetupAreHonest() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Not connected"].exists)
        XCTAssertFalse(app.buttons["OK"].isEnabled)
        app.buttons["Connection settings"].tap()
        XCTAssertTrue(app.buttons["Connect to TV"].exists)
        XCTAssertFalse(app.staticTexts["TV Keyboard link"].exists)
        XCTAssertTrue(app.staticTexts["10.0.0.9"].exists || app.textFields["TV IP address"].exists)
    }
}
