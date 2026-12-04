import XCTest
@testable import WebOSRemote

@MainActor final class ButtonWakeTests: XCTestCase {
    private let suite = "soflick-wake-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private var packets: [Data] = []
    private var wakeHosts: [String] = []
    private let host = "192.168.1.17"

    private func model() -> RemoteModel {
        RemoteModel(demo: false, defaults: defaults, sendWake: { tv, packet in
            self.packets.append(packet.data)
            self.wakeHosts.append(tv.host)
        }, makeSocket: { session, _ in
            session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
        })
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
        XCTAssertFalse(reopened.remoteControlsEnabled)
        reopened.host = host
        reopened.certificate = "changed"
        reopened.performRemoteAction { XCTFail("Certificate review is pending") }
        reopened.disconnect()
        reopened.performRemoteAction { XCTFail("Disconnect pauses remote controls") }
        XCTAssertTrue(wakeHosts.isEmpty)
    }
}
