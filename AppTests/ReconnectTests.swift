import XCTest
@testable import WebOSRemote

@MainActor final class ReconnectTests: XCTestCase {
    private let suite = "soflick-reconnect-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private var attempts: [URL] = []

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func makeModel(demo: Bool = false) -> RemoteModel {
        RemoteModel(demo: demo, defaults: defaults, sendWake: { _, _ in
            XCTFail("Automatic reconnect must never wake the TV")
        }, makeSocket: { session, destination in
            self.attempts.append(destination)
            // Exercise URLSession's real failure path without contacting anything on the LAN.
            return session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
        })
    }

    func testLaunchAndForegroundReconnectToAnExistingSavedAddressOnlyOnce() {
        defaults.set("192.168.1.17", forKey: "tvHost")
        let model = makeModel()
        model.didBecomeActive()
        model.didBecomeActive()
        XCTAssertEqual(attempts.map(\.host), ["192.168.1.17"])
        model.didEnterBackground()
        XCTAssertFalse(model.connecting)
        model.didBecomeActive()
        XCTAssertEqual(attempts.count, 2, "Returning to the remote must restore the saved TV")
        model.disconnect()
    }

    func testSampleAddressEditedAddressAndDemoStayOffline() {
        let model = makeModel()
        model.didBecomeActive()
        defaults.set("192.168.1.17", forKey: "tvHost")
        model.host = "192.168.1.18"
        model.didBecomeActive()
        makeModel(demo: true).didBecomeActive()
        XCTAssertTrue(attempts.isEmpty)
    }

    func testForegroundPreservesAPendingCertificateDecision() {
        defaults.set("192.168.1.17", forKey: "tvHost")
        let model = makeModel()
        model.certificate = "changed certificate"
        model.didEnterBackground()
        model.didBecomeActive()
        XCTAssertTrue(attempts.isEmpty, "A foreground event cannot approve a changed TV certificate")
        XCTAssertEqual(model.certificate, "changed certificate")
    }

    func testDisconnectSurvivesRelaunchAndConnectOptsBackIn() {
        defaults.set("192.168.1.17", forKey: "tvHost")
        let model = makeModel()
        model.didBecomeActive()
        model.disconnect()
        let reopened = makeModel()
        reopened.didBecomeActive()
        XCTAssertEqual(attempts.count, 1, "Manual Disconnect must remain in force after relaunch")
        reopened.connect()
        reopened.didEnterBackground()
        reopened.didBecomeActive()
        XCTAssertEqual(attempts.count, 3)
        reopened.disconnect()
    }

    func testInvalidEditDoesNotResumeThePreviouslyDisconnectedTV() {
        defaults.set("192.168.1.17", forKey: "tvHost")
        let model = makeModel()
        model.disconnect()
        model.host = "invalid"
        model.connect()
        makeModel().didBecomeActive()
        XCTAssertTrue(attempts.isEmpty)
    }

    func testTransportLossRetriesWithoutInputAndBackgroundCancelsPendingRetry() async throws {
        defaults.set("192.168.1.17", forKey: "tvHost")
        let model = makeModel()
        model.wakeMAC = "02:11:22:33:44:55"
        model.didBecomeActive()
        defer { model.disconnect() }
        let waitingAfterRetry = expectation(description: "The second failed connection schedules a delayed retry")
        let status = model.$status.sink { value in
            if self.attempts.count == 2 && value.contains("Reconnecting in") { waitingAfterRetry.fulfill() }
        }
        defer { status.cancel() }
        await fulfillment(of: [waitingAfterRetry], timeout: 8)
        model.didEnterBackground()
        try await Task.sleep(nanoseconds: 2_200_000_000)
        XCTAssertEqual(attempts.count, 2, "A scheduled reconnect must be cancelled while backgrounded")
    }
}
