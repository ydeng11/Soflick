import XCTest
@testable import WebOSRemote

@MainActor final class SpokenCommandModelTests: XCTestCase {
    private let suite = "soflick-spoken-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var model = RemoteModel(demo: true, defaults: defaults)

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testSpokenAppNameLaunchesIt() async {
        await model.runSpoken("open Jellyfin")
        XCTAssertTrue(model.notice.hasPrefix("Demo:"), "The command reached perform; got \(model.notice)")
        XCTAssertTrue(model.notice.contains("org.jellyfin.webos"))
        XCTAssertFalse(model.confirmTurnOff)
    }

    func testTurnOffAsksFirstBecauseSpeechRecognitionCanMishear() async {
        await model.runSpoken("turn off the TV")
        XCTAssertTrue(model.confirmTurnOff)
        XCTAssertFalse(model.notice.hasPrefix("Demo:"), "Nothing is sent until the user confirms")
    }

    func testUnknownWordsSayWhatWasHeardSoTheUserCanTellMisrecognitionFromAnUnsupportedCommand() async {
        await model.runSpoken("make me a sandwich")
        XCTAssertTrue(model.notice.contains("make me a sandwich"), model.notice)
        XCTAssertFalse(model.notice.hasPrefix("Demo:"))
        XCTAssertFalse(model.confirmTurnOff)
    }

    func testRecognisedCommandAlsoShowsWhatWasHeard() async {
        await model.runSpoken("音量调到20")
        XCTAssertTrue(model.notice.hasPrefix("Demo:"))
        XCTAssertTrue(model.notice.contains("20"))
    }

    private let host = "192.168.240.11"
    private var wakeHosts: [String] = []
    private var attempts: [URL] = []
    private func liveModel() -> RemoteModel {
        defaults.set(host, forKey: "tvHost")
        return RemoteModel(demo: false, defaults: defaults, sendWake: { tv, _ in self.wakeHosts.append(tv.host) },
                           makeSocket: { session, destination in
                               self.attempts.append(destination)
                               return session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
                           })
    }

    func testTurnOnTheTVTakesThePowerButtonPathSoTheOpenRemoteReconnectsAfterWaking() async {
        let model = liveModel()
        model.wakeMAC = "02:11:22:33:44:55"
        model.didBecomeActive()
        await model.runSpoken("turn on the TV")
        XCTAssertEqual(wakeHosts, [host])
        XCTAssertFalse(model.wakeNotice.isEmpty, "Like the power button, the remote says the TV was asked to wake and reconnects")
    }

    func testTurnOffWhileDisconnectedExplainsInsteadOfOpeningADialogThatCannotSendAnything() async {
        let model = liveModel()
        await model.runSpoken("关电视")
        XCTAssertFalse(model.confirmTurnOff, "Turn Off does nothing while the TV is not connected")
        XCTAssertTrue(model.notice.contains("关电视") && model.notice.contains("connected"), model.notice)
        XCTAssertTrue(attempts.isEmpty)
    }

    func testRecognizerNamesStayWithinApplesLimitWithInputsAndFavoritesFirst() {
        defaults.set(["zz.player"], forKey: "favoriteApps." + host)
        let model = liveModel()
        let filler: [[String: Any]] = (0..<130).map { ["id": "app.\($0)", "title": String(format: "App %03d", $0)] }
        model.applyDiscoveredInputs(["devices": [["id": "HDMI_2", "label": "AV Receiver"]]])
        model.applyDiscoveredApps(["apps": filler + [["id": "zz.player", "title": "Zz Player"], ["id": "com.webos.exampleapp.nav"],
                                                     ["id": "app.copy", "title": "App 000"]]])
        let names = model.spokenNames
        XCTAssertLessThanOrEqual(names.count, 100, "Apple asks for no more than 100 recognizer hints")
        XCTAssertEqual(Array(names.prefix(2)), ["AV Receiver", "Zz Player"], "The cap must not drop inputs or favorites, which sort last here")
        XCTAssertEqual(Set(names).count, names.count, "A repeated title wastes a slot")
        XCTAssertFalse(names.contains("com.webos.exampleapp.nav"), "An app the TV gives no title is not a name anyone says")
    }
}
