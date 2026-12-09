import XCTest
@testable import RemoteCore

final class RemoteCoreTests: XCTestCase {
    func testOnlyPrivateIPv4CanBeUsedAsTVEndpoint() throws {
        XCTAssertEqual(try TVEndpoint("10.0.0.9").url.absoluteString, "wss://10.0.0.9:3001/")
        for host in ["example.com", "8.8.8.8", "127.0.0.1", "10.0.0.9/path", "10.0.0.999", "172.32.0.1"] {
            XCTAssertThrowsError(try TVEndpoint(host))
        }
        XCTAssertNoThrow(try TVEndpoint("192.168.1.2"))
        XCTAssertNoThrow(try TVEndpoint("172.16.0.1"))
    }
    func testVolumeKeysUseTheTVAudioServiceNotThePointerSocket() {
        // LG routes volume through ssap://audio on the main connection; pointer-socket
        // VOLUMEUP/VOLUMEDOWN frames are dropped by the TV, so the buttons did nothing.
        XCTAssertEqual(RemoteButton.volumeUp.audioRequest, "audio/volumeUp")
        XCTAssertEqual(RemoteButton.volumeDown.audioRequest, "audio/volumeDown")
        for button in RemoteButton.allCases where button != .volumeUp && button != .volumeDown {
            XCTAssertNil(button.audioRequest, "\(button.rawValue) must stay a pointer key")
        }
    }
    func testPointerCannotRedirectCredentialsToAnotherDevice() throws {
        let tv = try TVEndpoint("10.0.0.9")
        XCTAssertNoThrow(try tv.pointerURL("wss://10.0.0.9:3001/resources/pointer"))
        for url in ["wss://10.0.0.8:3001/", "wss://evil.test/", "ws://10.0.0.9:3000/", "wss://user@10.0.0.9:3001/"] {
            XCTAssertThrowsError(try tv.pointerURL(url))
        }
    }
    func testPendingMotionCombinesBothAxesWithoutOvertakingClicksOrButtons() {
        var queue = PointerQueue()
        queue.append(.move(dx: 1.25, dy: -4))
        queue.append(.move(dx: 2, dy: 1))
        queue.append(.click)
        queue.append(.move(dx: -1, dy: 0.5))
        queue.append(.button(.back))

        XCTAssertEqual(queue.nextFrame(), "type:move\ndx:3.25\ndy:-3.0\ndown:0\n\n")
        XCTAssertEqual(queue.nextFrame(), "type:click\n\n", "Tap must select where the preceding drag landed")
        XCTAssertEqual(queue.nextFrame(), "type:move\ndx:-1.0\ndy:0.5\ndown:0\n\n")
        XCTAssertEqual(queue.nextFrame(), RemoteButton.back.frame)
        XCTAssertNil(queue.nextFrame())
    }

    func testWheelStepsCombineWithoutOvertakingPointerMovesOrClicks() {
        var queue = PointerQueue()
        queue.append(.scroll(steps: 0))
        queue.append(.move(dx: 4, dy: 2))
        queue.append(.scroll(steps: 1))
        queue.append(.scroll(steps: 2))
        queue.append(.scroll(steps: -2))
        queue.append(.click)
        queue.append(.scroll(steps: -1))

        XCTAssertEqual(queue.nextFrame(), "type:move\ndx:4.0\ndy:2.0\ndown:0\n\n")
        XCTAssertEqual(queue.nextFrame(), "type:scroll\ndx:0\ndy:3\n\n")
        XCTAssertEqual(queue.nextFrame(), "type:scroll\ndx:0\ndy:-2\n\n", "Reversing at the end of a page must still scroll back")
        XCTAssertEqual(queue.nextFrame(), "type:click\n\n", "A tap after scrolling must act on the scrolled page")
        XCTAssertEqual(queue.nextFrame(), "type:scroll\ndx:0\ndy:-1\n\n")
        XCTAssertNil(queue.nextFrame())
    }

    func testVolumeRockerSendsOneNativeRemoteKeyPerTap() {
        var queue = PointerQueue()
        for key in [RemoteButton.volumeUp, .volumeDown, .mute] { queue.append(.button(key)) }
        for name in ["VOLUMEUP", "VOLUMEDOWN", "MUTE"] {
            XCTAssertEqual(queue.nextFrame(), "type:button\nname:\(name)\n\n")
        }
        XCTAssertNil(queue.nextFrame())
    }

    func testPlaybackToggleUsesOnlyTheActivePlayersReportedState() {
        let players = [["appId": "music", "playState": "paused"], ["appId": "netflix", "playState": "playing"]]
        XCTAssertEqual(PlaybackAction.toggle(players, foreground: "netflix"), .pause)
        XCTAssertEqual(PlaybackAction.toggle(players, foreground: "music"), .play)
        XCTAssertNil(PlaybackAction.toggle(players, foreground: nil), "Two different players cannot determine a single toggle action")
        XCTAssertNil(PlaybackAction.toggle(players, foreground: "browser"))
        XCTAssertNil(PlaybackAction.toggle([["playState": "starting"]], foreground: nil))
        XCTAssertNil(PlaybackAction.toggle([], foreground: nil))
        XCTAssertEqual(PlaybackAction.toggle([["appId": "netflix", "playState": "paused"]], foreground: nil), .play)
    }

    func testStationaryFingerProducesNoPointerTraffic() {
        var queue = PointerQueue()
        queue.append(.move(dx: 0, dy: 0))
        XCTAssertNil(queue.nextFrame())
    }

    func testRegistrationUsesOwnKeyAndUnsignedMinimalManifest() throws {
        let data = try Wire.registration(key: "own-key").data(using: .utf8)!
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let payload = json["payload"] as! [String: Any]
        XCTAssertEqual(payload["client-key"] as? String, "own-key")
        XCTAssertEqual(payload["forcePairing"] as? Bool, false)
        let manifest = payload["manifest"] as! [String: Any]
        XCTAssertNil(manifest["signatures"])
        XCTAssertEqual(Set(manifest["permissions"] as! [String]), Set(["CONTROL_INPUT_JOYSTICK", "CONTROL_AUDIO", "CONTROL_INPUT_MEDIA_PLAYBACK", "LAUNCH", "CONTROL_MOUSE_AND_KEYBOARD", "READ_INSTALLED_APPS", "READ_INPUT_DEVICE_LIST", "CONTROL_INPUT_TV", "CONTROL_INPUT_TEXT", "READ_RUNNING_APPS", "READ_NETWORK_STATE", "CONTROL_POWER"]), "Pairing must allow network adapter discovery, power off and TV controls")
    }
    func testPromptAcknowledgementDoesNotMeanPaired() throws {
        var pairing = PairingState()
        try pairing.receive(#"{"id":"register_0","type":"response","payload":{"pairingType":"PROMPT"}}"#)
        XCTAssertEqual(pairing.phase, .awaitingApproval)
        XCTAssertNil(pairing.key)
        try pairing.receive(#"{"id":"register_0","type":"registered","payload":{"client-key":"new-key"}}"#)
        XCTAssertEqual(pairing.phase, .ready)
        XCTAssertEqual(pairing.key, "new-key")
    }
    func testReconnectCanReuseOnlyThisClientsExistingKey() throws {
        var pairing = PairingState(key: "this-phones-key")
        try pairing.receive(#"{"id":"register_0","type":"registered","payload":{}}"#)
        XCTAssertEqual(pairing.phase, .ready)
        XCTAssertEqual(pairing.key, "this-phones-key")
    }
    func testPairingFailureAndMissingKeyNeverEnableControls() throws {
        var pairing = PairingState()
        try pairing.receive(#"{"id":"register_0","type":"registered","payload":{}}"#)
        XCTAssertNotEqual(pairing.phase, .ready)
        try pairing.receive(#"{"id":"register_0","type":"error","error":"403 cancelled"}"#)
        XCTAssertEqual(pairing.phase, .failed("403 cancelled"))
    }
    func testArrowAndMediaButtonsUseTheExactLGKeyNames() {
        let expected: [(RemoteButton, String)] = [(.up, "UP"), (.down, "DOWN"), (.left, "LEFT"), (.right, "RIGHT"),
                                                  (.rewind, "REWIND"), (.fastForward, "FASTFORWARD"), (.settings, "MENU")]
        for (button, name) in expected {
            XCTAssertEqual(button.frame, "type:button\nname:\(name)\n\n", "The TV only understands these exact LG key names, so \(name) must not be renamed")
        }
    }
    func testButtonsAndAppShortcutsHaveExactWireSemantics() throws {
        XCTAssertEqual(RemoteButton.ok.frame, "type:button\nname:ENTER\n\n", "OK must confirm keyboard focus rather than click the mouse pointer")
        XCTAssertEqual(RemoteButton.back.frame, "type:button\nname:BACK\n\n")
        XCTAssertEqual(RemoteButton.home.frame, "type:button\nname:HOME\n\n")
        XCTAssertTrue(try Wire.request(id: "play", uri: "media.controls/play").contains("ssap://media.controls/play"))
        XCTAssertEqual(Set(TVApp.allCases.map(\.rawValue)), Set(["youtube.leanback.v4", "com.biliwebos.app", "org.sostk.wpebrowser", "space.nuvio.webos", "org.jellyfin.webos"]))
        let request = try Wire.request(id: "1", uri: "com.webos.media/getForegroundAppInfo")
        XCTAssertTrue(request.contains("ssap://com.webos.media/getForegroundAppInfo"))
    }
    func testMarkedTextCannotEscapeEvenIfSendIsPressed() throws {
        XCTAssertThrowsError(try CommittedText.snapshot("zhong", marked: true))
        XCTAssertEqual(try CommittedText.snapshot("中文𠮷", marked: false), "中文𠮷")
        XCTAssertThrowsError(try CommittedText.snapshot("", marked: false))
        XCTAssertNoThrow(try CommittedText.snapshot(String(repeating: "𠮷", count: 2000), marked: false))
        XCTAssertThrowsError(try CommittedText.snapshot(String(repeating: "𠮷", count: 2001), marked: false))
    }
    func testCompanionURLMustMatchTVAndTokenNeverEntersBody() throws {
        let config = try CompanionConfig(link: "http://10.0.0.9:7788/?t=private%2Btoken", tv: TVEndpoint("10.0.0.9"))
        let request = try config.request(action: "insert", app: .biliTV, text: "中文𠮷")
        XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "private+token")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
        XCTAssertEqual(body["text"], "中文𠮷")
        XCTAssertEqual(body["appId"], TVApp.biliTV.rawValue)
        XCTAssertNil(body["t"])
        XCTAssertThrowsError(try CompanionConfig(link: "http://10.0.0.8:7788/?t=secret", tv: TVEndpoint("10.0.0.9")))
    }
    func testLiveCompanionDeletionCarriesTheCharacterCountAndExpectedApp() throws {
        let config = try CompanionConfig(link: "http://10.0.0.8:7788/?t=secret", tv: TVEndpoint("10.0.0.8"))
        let request = try config.request(action: "delete", app: .wren, count: 2)
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        XCTAssertEqual(request.url?.path, "/api/delete")
        XCTAssertEqual(body["count"] as? Int, 2)
        XCTAssertEqual(body["appId"] as? String, TVApp.wren.rawValue)
        XCTAssertNil(body["t"])
    }
    func testTextTransactionStopsOnForegroundChangeOrFailedClear() async throws {
        let recorder = HTTPRecorder()
        let input = CompanionInput(send: { request in try await recorder.send(request) })
        let config = try CompanionConfig(link: "http://10.0.0.9:7788/?t=secret", tv: TVEndpoint("10.0.0.9"))
        await recorder.setFailure("clear")
        do { try await input.send(text: "中文", marked: false, app: .youTube, config: config, status: .init(appId: TVApp.youTube.rawValue, supported: true, pairing: "ready")); XCTFail("clear failure must stop insert and enter") } catch {}
        let paths = await recorder.paths
        XCTAssertEqual(paths, ["/api/clear"])
        await recorder.reset()
        do { try await input.send(text: "中文", marked: false, app: .biliTV, config: config, status: .init(appId: TVApp.wren.rawValue, supported: true, pairing: "ready")); XCTFail("must not type into another app") } catch {}
        let empty = await recorder.paths
        XCTAssertTrue(empty.isEmpty)
    }
    func testChineseSearchIntegrationClearInsertEnterInOrder() async throws {
        let recorder = HTTPRecorder()
        let input = CompanionInput(send: { request in try await recorder.send(request) })
        let config = try CompanionConfig(link: "http://10.0.0.9:7788/?t=secret", tv: TVEndpoint("10.0.0.9"))
        try await input.send(text: "中文𠮷", marked: false, app: .youTube, config: config, status: .init(appId: TVApp.youTube.rawValue, supported: true, pairing: "ready"))
        let paths = await recorder.paths
        XCTAssertEqual(paths, ["/api/clear", "/api/insert", "/api/enter"])
        let body = await recorder.bodies[1]
        XCTAssertEqual(body["text"], "中文𠮷")
    }
    func testComposingAndUnsupportedTargetsProduceNoHTTPRequests() async throws {
        let recorder = HTTPRecorder()
        let input = CompanionInput(send: { request in try await recorder.send(request) })
        let config = try CompanionConfig(link: "http://10.0.0.9:7788/?t=secret", tv: TVEndpoint("10.0.0.9"))
        for (text, marked, app) in [("zhong", true, TVApp.biliTV), ("中文", false, TVApp.nuvio)] {
            do { try await input.send(text: text, marked: marked, app: app, config: config, status: .init(appId: app.rawValue, supported: true, pairing: "ready")); XCTFail("Unsafe input must be rejected") } catch {}
        }
        let paths = await recorder.paths
        XCTAssertTrue(paths.isEmpty)
    }
    func testFailedInsertCannotSubmitOrRetryChineseSearch() async throws {
        let recorder = HTTPRecorder()
        await recorder.setFailure("insert")
        let input = CompanionInput(send: { request in try await recorder.send(request) })
        let config = try CompanionConfig(link: "http://10.0.0.9:7788/?t=secret", tv: TVEndpoint("10.0.0.9"))
        do { try await input.send(text: "中文", marked: false, app: .youTube, config: config, status: .init(appId: TVApp.youTube.rawValue, supported: true, pairing: "ready")); XCTFail("Failed insert must never submit") } catch {}
        let paths = await recorder.paths
        XCTAssertEqual(paths, ["/api/clear", "/api/insert"])
    }

    func testTouchpadEdgesActAsArrowKeysAndCenterClicks() {
        // One pad replaces the separate D-pad: edge taps move TV focus, the center keeps pointer clicks.
        func frame(_ x: Double, _ y: Double) -> String? {
            var queue = PointerQueue(); queue.append(.tap(x: x, y: y)); return queue.nextFrame()
        }
        XCTAssertEqual(frame(0.5, 0.05), RemoteButton.up.frame)
        XCTAssertEqual(frame(0.5, 0.95), RemoteButton.down.frame)
        XCTAssertEqual(frame(0.05, 0.5), RemoteButton.left.frame)
        XCTAssertEqual(frame(0.95, 0.5), RemoteButton.right.frame)
        XCTAssertEqual(frame(0.5, 0.5), "type:click\n\n", "Center taps must still click under the cursor")
        XCTAssertEqual(frame(0.05, 0.05), RemoteButton.up.frame, "Corners resolve to the top/bottom band")
    }
}
actor HTTPRecorder {
    var paths: [String] = []
    var bodies: [[String: String]] = []
    var failure: String?
    func setFailure(_ value: String) { failure = value }
    func reset() { paths = []; bodies = []; failure = nil }
    func send(_ request: URLRequest) throws {
        paths.append(request.url!.path)
        bodies.append(try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String])
        if request.url!.lastPathComponent == failure { throw RemoteError.message("clear-failed") }
    }
}
