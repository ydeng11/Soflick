import XCTest
@testable import WebOSRemote

@MainActor final class ButtonWakeTests: XCTestCase {
    private let suite = "soflick-wake-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private var wakeHosts: [String] = []
    private let host = "192.168.1.17"

    private func model() -> RemoteModel {
        RemoteModel(demo: false, defaults: defaults, sendWake: { tv, _ in
            self.wakeHosts.append(tv.host)
        }, makeSocket: { session, _ in
            session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
        })
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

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
