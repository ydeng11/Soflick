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
    func testTouchpadEdgesSendArrowsAndCenterStillClicks() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let pad = app.buttons["Cursor touchpad"]
        for (x, y, notice) in [(0.5, 0.08, "UP"), (0.5, 0.92, "DOWN"), (0.08, 0.5, "LEFT"), (0.92, 0.5, "RIGHT")] {
            pad.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
            XCTAssertTrue(app.staticTexts["Demo: \(notice)"].waitForExistence(timeout: 3), "Edge tap must send \(notice), not a pointer click")
        }
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Demo: Cursor click"].waitForExistence(timeout: 3), "Center tap must keep clicking under the cursor")
    }
    func testMediaAndSettingsKeysReachTheTV() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        for (label, notice) in [("Rewind", "REWIND"), ("Fast forward", "FASTFORWARD"), ("TV settings", "MENU"), ("OK", "ENTER")] {
            app.buttons[label].tap()
            XCTAssertTrue(app.staticTexts["Demo: \(notice)"].waitForExistence(timeout: 3), "\(label) must send \(notice)")
        }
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
    func testTouchpadMovesTheCursorWithoutScrollingAndTapsSelect() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let pad = app.buttons["Cursor touchpad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 2))
        for delta in [CGVector(dx: 85, dy: -65), CGVector(dx: -50, dy: 90)] {
            pad.tap()
            XCTAssertTrue(app.staticTexts["Demo: Cursor click"].exists)
            let before = pad.frame
            let start = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(delta))
            XCTAssertTrue(app.staticTexts["Demo: Cursor moved"].exists, "Lifting after a drag must leave the cursor at its destination without clicking")
            XCTAssertEqual(pad.frame.minY, before.minY, accuracy: 2, "A vertical drag inside the pad must control the TV without scrolling the remote")
        }
    }
    func testScrollStripKeepsTheGestureWhereItStarted() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let pad = app.buttons["Cursor touchpad"]
        let strip = app.descendants(matching: .any)["TV page scroll strip"].firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(strip.frame.minX, pad.frame.maxX - 1)
        pad.tap() // Make the demo feedback visible before measuring the layout.
        let top = pad.frame.minY
        let stripCenter = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let padTop = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.2))
        stripCenter.press(forDuration: 0.05, thenDragTo: padTop)
        XCTAssertTrue(app.staticTexts["Demo: Scroll down"].exists, "Swiping up and leaving the strip should reveal more of the page")
        stripCenter.tap()
        XCTAssertTrue(app.staticTexts["Demo: Scroll down"].exists, "Tapping the wheel surface must not select a link")
        stripCenter.press(forDuration: 0.05, thenDragTo: stripCenter.withOffset(CGVector(dx: 0, dy: 80)))
        XCTAssertTrue(app.staticTexts["Demo: Scroll up"].exists)
        XCTAssertEqual(pad.frame.minY, top, accuracy: 2, "Using the wheel must not scroll the phone remote")
        padTop.press(forDuration: 0.05, thenDragTo: stripCenter)
        XCTAssertTrue(app.staticTexts["Demo: Cursor moved"].exists, "Pointing across the strip must still move the cursor")
    }

    func testVolumeRockerStandsBesideTheMediaRowsWithRoomyKeys() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        // A slider only reaches TV speakers; volume keys reach receivers too, so steps are the one control.
        XCTAssertFalse(app.sliders["volumeSlider"].exists)
        let up = app.buttons["Volume up"], down = app.buttons["Volume down"], apps = app.buttons["Apps"]
        let play = app.buttons["Play/Pause"], inputs = app.buttons["Inputs"], mute = app.buttons["Mute"]
        XCTAssertTrue(up.isHittable && down.isHittable)
        // Like the Magic Remote's VOL rocker: + over −, sharing one column, each a full thumb target.
        XCTAssertLessThan(up.frame.maxY, down.frame.minY + 1, "Volume up must sit above volume down")
        XCTAssertEqual(up.frame.midX, down.frame.midX, accuracy: 2, "The rocker is one column")
        for key in [up, down] {
            XCTAssertGreaterThanOrEqual(key.frame.width, 44, "Volume keys must not be cramped")
            XCTAssertGreaterThanOrEqual(key.frame.height, 44, "Volume keys must not be cramped")
        }
        XCTAssertGreaterThan(up.frame.minX, inputs.frame.maxX, "The rocker stands beside the rows, not inside them")
        XCTAssertGreaterThan(up.frame.minX, play.frame.maxX)
        XCTAssertEqual(mute.frame.midY, play.frame.midY, accuracy: 4, "Mute sits with playback")
        XCTAssertLessThan(apps.frame.height, 50, "Apps must stay on one line")
        XCTAssertLessThan(inputs.frame.height, 50, "Inputs must stay on one line")
        XCTAssertLessThanOrEqual(up.frame.maxX, app.windows.firstMatch.frame.maxX, "The rocker must fit the screen")
        XCTAssertEqual(app.staticTexts["volumeStatus"].label, "12", "A TV that reports its level still shows it")
        up.tap()
        XCTAssertTrue(app.staticTexts["Demo: VOLUMEUP"].waitForExistence(timeout: 2))
        down.tap()
        XCTAssertTrue(app.staticTexts["Demo: VOLUMEDOWN"].waitForExistence(timeout: 2))
        app.buttons["Mute"].tap()
        XCTAssertTrue(app.staticTexts["Demo: Muted"].exists)
        XCTAssertEqual(app.staticTexts["volumeStatus"].label, "Muted", "The remote must show that the TV is muted")
        app.buttons["Unmute"].tap()
        XCTAssertTrue(app.staticTexts["Demo: Unmuted"].exists)
        XCTAssertEqual(app.staticTexts["volumeStatus"].label, "12")
        for (label, result) in [("Play/Pause", "Pause"), ("Play/Pause", "Play")] {
            let button = app.buttons[label]
            XCTAssertTrue(button.isHittable)
            button.tap()
            XCTAssertTrue(app.staticTexts["Demo: " + result].exists)
        }
        XCTAssertFalse(app.buttons["Play"].exists)
        XCTAssertFalse(app.buttons["Pause"].exists)
    }

    func testPowerButtonAsksBeforeTurningOffTheTV() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        app.buttons["Turn off TV"].tap()
        XCTAssertTrue(app.buttons["Turn Off"].waitForExistence(timeout: 2), "Power must ask before turning the TV off")
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        XCTAssertFalse(app.staticTexts["Demo: TV off"].exists, "Cancel must not turn the TV off")
        app.buttons["Turn off TV"].tap()
        app.buttons["Turn Off"].tap()
        XCTAssertTrue(app.staticTexts["Demo: TV off"].waitForExistence(timeout: 2))
    }

    func testPowerWakesASleepingTVWithoutAskingToTurnItOff() {
        let app = XCUIApplication()
        let host = "192.168.254.238"
        app.launchArguments = ["-tvHost", host, "-wakeMAC." + host, "02:00:00:12:34:56", "-tvReconnectPaused", "NO"]
        app.launch()
        XCTAssertFalse(app.buttons["Turn off TV"].exists, "A TV that is not connected cannot be turned off")
        let power = app.buttons["Turn on TV"]
        XCTAssertTrue(power.isEnabled, "Power must be usable to wake a sleeping TV")
        power.tap()
        XCTAssertFalse(app.buttons["Turn Off"].exists, "Waking must not show the turn-off confirmation")
        let feedback = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Wake requested' OR label BEGINSWITH 'Join the same local network' OR label BEGINSWITH 'Wake request failed'")).firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 3), "Power must send Wake-on-LAN")
    }

    func testStoredMACIsVisibleAndHelpIsShownOnlyOnRequest() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let host = "192.168.254.231"
        let mac = "02:00:00:12:34:56"
        app.launchArguments = ["-tvHost", host, "-discoveredWakeMACs." + host, "(\"" + mac + "\")", "-tvReconnectPaused", "YES"]
        app.launch()
        app.buttons["Connection settings"].tap()
        XCTAssertEqual(app.textFields["TV MAC address"].value as? String, mac)
        XCTAssertTrue(app.staticTexts["TV MAC address"].exists, "A saved value should still have a visible field label")
        XCTAssertFalse(app.staticTexts["keyboardStatus"].exists)
        let explanation = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'TV On With Mobile'")).firstMatch
        XCTAssertFalse(explanation.exists)
        app.buttons["About TV MAC address"].tap()
        XCTAssertTrue(explanation.waitForExistence(timeout: 3))
        app.buttons["Close help"].tap()
        XCTAssertFalse(explanation.exists)
        XCTAssertEqual(app.textFields["TV MAC address"].value as? String, mac)
    }

    func testConfiguredSleepingTVOffersRemoteControlsWithoutWakingFromSettings() {
        let app = XCUIApplication()
        let host = "192.168.254.237"
        app.launchArguments = ["-tvHost", host, "-wakeMAC." + host, "02:00:00:12:34:56", "-tvReconnectPaused", "NO"]
        app.launch()
        for label in ["OK", "Rewind", "Fast forward", "TV settings", "Home", "Back", "Keyboard", "Apps", "Inputs", "Cursor touchpad", "Volume up", "Volume down", "Mute", "Play/Pause"] {
            XCTAssertTrue(app.buttons[label].isEnabled, label)
        }
        app.buttons["Connection settings"].tap()
        XCTAssertTrue(app.textFields["TV MAC address"].exists)
        app.buttons["Done"].tap()
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Wake requested'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Join the same local network'")).firstMatch.exists)
        app.buttons["Keyboard"].tap()
        let feedback = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Wake requested' OR label BEGINSWITH 'Join the same local network' OR label BEGINSWITH 'Wake request failed'")).firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 3))
        XCTAssertFalse(app.otherElements["tvKeyboardPanel"].exists, "The wake-up press must not also open an editor")
    }

    func testDisconnectedControlsAndSetupAreHonest() {
        let app = XCUIApplication()
        app.launchArguments = ["-tvReconnectPaused", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Not connected"].exists)
        for label in ["Volume up", "Volume down", "Mute", "Play/Pause"] {
            XCTAssertFalse(app.buttons[label].isEnabled)
        }
        XCTAssertFalse(app.buttons["OK"].isEnabled)
        XCTAssertFalse(app.buttons["Cursor touchpad"].isEnabled)
        app.buttons["Connection settings"].tap()
        XCTAssertTrue(app.buttons["Connect to TV"].exists)
        XCTAssertFalse(app.staticTexts["TV Keyboard link"].exists)
        XCTAssertTrue(app.staticTexts["10.0.0.9"].exists || app.textFields["TV IP address"].exists)
    }
}
