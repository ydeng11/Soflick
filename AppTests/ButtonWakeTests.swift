import XCTest
@testable import WebOSRemote

@MainActor final class ButtonWakeTests: XCTestCase {
    private let suite = "soflick-wake-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private var packets: [Data] = []
    private var wakeHosts: [String] = []
    private let host = "192.168.1.17"

    private let certificateChanged = "The TV certificate changed. Review it in Connection Settings before reconnecting."
    private let notConnected = "Soflick isn't connected to the TV. Open Connection Settings to connect."
    private let wokeButNoConnection = "Soflick woke the TV but couldn't connect. If the TV's IP address changed, update it in Connection Settings."
    private let unreachable = "Soflick can't reach the TV. Turn the TV on, or add its MAC address in Connection Settings so Soflick can wake it."

    private func model(wakeTimeout: TimeInterval = 40) -> RemoteModel {
        RemoteModel(demo: false, defaults: defaults, sendWake: { tv, packet in
            self.packets.append(packet.data)
            self.wakeHosts.append(tv.host)
        }, makeSocket: { session, _ in
            session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
        }, wakeTimeout: wakeTimeout)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testDiscoveredAdaptersSurviveRelaunchAndOnlyWakeOnButtonPress() throws {
        defaults.set(host, forKey: "tvHost")
        let tv = try TVEndpoint(host)
        let wired = "02:11:22:33:44:55", wifi = "02:11:22:33:44:66"
        let model = model()
        model.saveDiscoveredWakeAddresses(["wiredInfo": ["macAddress": wired],
                                           "wifiInfo": ["macAddress": wifi]], for: tv)
        model.saveDiscoveredWakeAddresses(["wiredInfo": ["macAddress": "invalid"]], for: tv)
        let reopened = self.model()
        reopened.didBecomeActive()
        defer { reopened.disconnect() }
        XCTAssertTrue(packets.isEmpty)
        reopened.performRemoteAction { XCTFail("Wake press should be consumed") }
        XCTAssertEqual(packets, [try XCTUnwrap(WakePacket(wired)).data, try XCTUnwrap(WakePacket(wifi)).data])
        reopened.saveDiscoveredWakeAddresses(["wiredInfo": ["macAddress": wired, "state": "disconnected"],
                                             "wifiInfo": ["macAddress": wifi, "state": "connected"]], for: tv)
        XCTAssertEqual(self.model().wakeMAC, wifi)
    }

    func testAutomaticDiscoveryRespectsManualOverridesOptOutAndHostChanges() throws {
        defaults.set(host, forKey: "tvHost")
        let remote = model(), tv = try TVEndpoint(host)
        let info = ["wifiInfo": ["macAddress": "02:11:22:33:44:66"]]
        remote.wakeMAC = "02:11:22:33:44:55"
        remote.saveDiscoveredWakeAddresses(info, for: tv)
        XCTAssertEqual(remote.wakeMAC, "02:11:22:33:44:55")
        remote.wakeMAC = ""
        remote.saveDiscoveredWakeAddresses(info, for: tv)
        XCTAssertEqual(model().wakeMAC, "")
        remote.useDiscoveredWakeAddresses()
        XCTAssertEqual(remote.wakeMAC, "02:11:22:33:44:66")
        remote.host = "192.168.1.18"
        remote.saveDiscoveredWakeAddresses(info, for: tv)
        XCTAssertEqual(remote.wakeMAC, "")
    }

    func testOnlyAnExplicitOfflineRemoteActionWakesAndDoesNotReplay() {
        defaults.set(host, forKey: "tvHost")
        let remote = model()
        remote.wakeMAC = "02:11:22:33:44:55"
        remote.didBecomeActive()
        remote.didEnterBackground()
        remote.didBecomeActive()
        XCTAssertTrue(wakeHosts.isEmpty)
        var commands = 0
        remote.performRemoteAction { commands += 1 }
        XCTAssertEqual(wakeHosts, [host])
        remote.ready = true
        XCTAssertEqual(commands, 0)
        remote.performRemoteAction { commands += 1 }
        XCTAssertEqual(commands, 1)
        XCTAssertEqual(wakeHosts, [host])
        remote.disconnect()
    }

    func testSavedFavoriteIsAvailableAsAWakeButtonBeforeCatalogDiscovery() {
        defaults.set(host, forKey: "tvHost")
        defaults.set(["netflix"], forKey: "favoriteApps." + host)
        let remote = model()
        remote.wakeMAC = "02:11:22:33:44:55"
        remote.didBecomeActive()
        defer { remote.disconnect() }
        XCTAssertEqual(remote.remoteShortcuts.map(\.id), ["netflix"])
        XCTAssertTrue(remote.installedApps.isEmpty, "Offline shortcuts cannot stand in for a live TV catalog")
    }

    func testWakeSettingsFollowTheHostAndRespectDisconnectAndCertificateReview() {
        defaults.set(host, forKey: "tvHost")
        let remote = model()
        remote.wakeMAC = "02:11:22:33:44:55"
        let reopened = model()
        reopened.didBecomeActive()
        XCTAssertTrue(reopened.remoteControlsEnabled)
        reopened.host = "192.168.1.18"
        XCTAssertEqual(reopened.wakeMAC, "")
        reopened.performRemoteAction { XCTFail("An edited address has not been connected yet") }
        XCTAssertEqual(reopened.connectionProblem, notConnected, "The press must say why nothing happened")
        reopened.host = host
        reopened.certificate = "changed"
        reopened.performRemoteAction { XCTFail("Certificate review is pending") }
        XCTAssertEqual(reopened.connectionProblem, certificateChanged, "A changed certificate needs review, not a wake")
        reopened.disconnect()
        reopened.performRemoteAction { XCTFail("Disconnect pauses remote controls") }
        XCTAssertEqual(reopened.connectionProblem, notConnected)
        XCTAssertTrue(wakeHosts.isEmpty)
    }

    func testOnlyAConnectedAddressCountsAsSetUp() {
        XCTAssertTrue(RemoteModel(demo: true, defaults: defaults).hasSavedTV, "The demo needs no setup")
        let fresh = model()
        XCTAssertFalse(fresh.hasSavedTV, "The sample address was never connected, so first use must offer setup")
        fresh.performRemoteAction { XCTFail("No TV is set up") }
        XCTAssertEqual(fresh.connectionProblem, notConnected, "A press before setup must lead to Connection Settings")
        fresh.host = host
        fresh.connect()
        defer { fresh.disconnect() }
        XCTAssertTrue(fresh.hasSavedTV, "Once connected, a TV that is off later must not bring setup back")
    }

    func testAnOfflineTVWithoutAWakeAddressExplainsThePressInsteadOfGreyingOut() {
        defaults.set(host, forKey: "tvHost")
        let remote = model()
        remote.didBecomeActive()
        defer { remote.disconnect() }
        XCTAssertTrue(remote.remoteControlsEnabled, "Greyed-out controls give no hint why the remote does nothing")
        remote.performRemoteAction { XCTFail("No command may run while the TV is offline") }
        XCTAssertEqual(remote.connectionProblem, unreachable)
        remote.dismissConnectionProblem()
        XCTAssertNil(remote.connectionProblem)
        remote.wakeMAC = "02:11:22"
        remote.performRemoteAction { XCTFail("An invalid wake address cannot wake the TV") }
        XCTAssertEqual(remote.connectionProblem, unreachable)
        XCTAssertTrue(wakeHosts.isEmpty)
    }

    func testAWakeThatNeverConnectsPointsToTheAddressInsteadOfWakingAgain() async throws {
        defaults.set(host, forKey: "tvHost")
        let remote = model(wakeTimeout: 0.05)
        remote.wakeMAC = "02:11:22:33:44:55"
        remote.didBecomeActive()
        defer { remote.disconnect() }
        remote.performRemoteAction { XCTFail("The wake press must not also send a command") }
        XCTAssertEqual(wakeHosts, [host])
        XCTAssertNil(remote.connectionProblem, "A fresh wake gets its chance to connect first")
        try await Task.sleep(nanoseconds: 300_000_000)
        remote.performRemoteAction { XCTFail("The TV never connected") }
        XCTAssertEqual(remote.connectionProblem, wokeButNoConnection)
        XCTAssertEqual(wakeHosts, [host], "Waking the old address again cannot help when the TV's address changed")
        remote.dismissConnectionProblem()
        remote.didEnterBackground()
        remote.didBecomeActive()
        remote.performRemoteAction { XCTFail("The wake press must not also send a command") }
        XCTAssertEqual(wakeHosts, [host, host], "Coming back to the remote gives waking another try")
    }
}
