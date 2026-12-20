import XCTest
import Security
@testable import WebOSRemote

@MainActor final class VoiceCommandTests: XCTestCase {
    private let suite = "soflick-voice-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private var attempts: [URL] = []
    private var wakeHosts: [String] = []
    private var packets: [Data] = []
    private let pairedHost = "192.168.240.3"

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        for account in ["pairing:", "certificate:"] {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.ihelio.webosremote",
                           kSecAttrAccount as String: account + pairedHost] as CFDictionary)
        }
    }

    private func makeModel(demo: Bool = false) -> RemoteModel {
        RemoteModel(demo: demo, defaults: defaults, sendWake: { tv, packet in
            self.wakeHosts.append(tv.host)
            self.packets.append(packet.data)
        }, makeSocket: { session, destination in
            self.attempts.append(destination)
            return session.webSocketTask(with: URL(string: "wss://127.0.0.1:1/")!)
        })
    }

    private func assertThrows(_ command: TVCommand, on model: RemoteModel, _ message: String, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await model.perform(command)
            XCTFail(message, file: file, line: line)
        } catch is RemoteError {
        } catch { XCTFail("Siri speaks a RemoteError's reason; got \(error)", file: file, line: line) }
    }

    func testDisconnectStaysInForceForSpokenCommands() async {
        defaults.set("192.168.240.1", forKey: "tvHost")
        let model = makeModel()
        model.disconnect()
        await assertThrows(.setMute(true), on: model, "A spoken command must not undo the user's Disconnect")
        XCTAssertTrue(attempts.isEmpty)
    }

    func testNoPairingKeyMeansNoConnectionAttemptAndNoPromptOnTheTV() async {
        defaults.set("192.168.240.2", forKey: "tvHost")
        let model = makeModel()
        await assertThrows(.turnOff, on: model, "Without a saved key the TV would show a pairing prompt nobody can see")
        XCTAssertTrue(attempts.isEmpty)
    }

    func testUnsetTVNeverConnects() async {
        let model = makeModel()
        await assertThrows(.volumeStep(up: true), on: model, "The sample address was never set up")
        XCTAssertTrue(attempts.isEmpty)
    }

    func testUnreachableTVFailsFastWithoutLeavingTheAppDisconnected() async throws {
        let host = pairedHost
        try SecretStore.save("test-key", as: "pairing:" + host)
        try SecretStore.save("AA:BB", as: "certificate:" + host)
        defaults.set(host, forKey: "tvHost")
        let model = makeModel()
        let started = Date()
        await assertThrows(.setVolume(20), on: model, "A TV that never answers must not report success")
        XCTAssertLessThan(Date().timeIntervalSince(started), 10.5)
        XCTAssertEqual(attempts.map(\.host), [host])
        XCTAssertFalse(model.connecting, "A failed background command must not leave a connection attempt running")
        XCTAssertFalse(defaults.bool(forKey: "tvReconnectPaused"), "One failed command must not stop the app reconnecting later")
    }

    func testWakeSendsToTheSavedAddressesWithoutOpeningAConnection() async throws {
        let host = "192.168.240.4"
        defaults.set(host, forKey: "tvHost")
        let model = makeModel()
        model.wakeMAC = "02:11:22:33:44:55"
        try await model.perform(.wake)
        XCTAssertEqual(wakeHosts, [host])
        XCTAssertEqual(packets, [try XCTUnwrap(WakePacket("02:11:22:33:44:55")).data])
        XCTAssertTrue(attempts.isEmpty, "Turning on a TV that is off has nothing to connect to")
    }

    func testWakeWithoutAKnownAddressTellsSiriWhy() async {
        defaults.set("192.168.240.5", forKey: "tvHost")
        let model = makeModel()
        await assertThrows(.wake, on: model, "No MAC means nothing was sent")
        XCTAssertTrue(wakeHosts.isEmpty)
    }

    func testDemoOnlyLeavesANotice() async throws {
        let model = makeModel(demo: true)
        try await model.perform(.setMute(true))
        XCTAssertTrue(model.notice.hasPrefix("Demo:"))
        XCTAssertTrue(attempts.isEmpty)
    }
}

@MainActor final class VoiceCatalogTests: XCTestCase {
    private let suite = "soflick-voice-catalog-" + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    func testDiscoveredAppsAndInputsAnswerSiriWhileTheTVIsOffAndTheAppIsClosed() {
        defaults.set("192.168.240.9", forKey: "tvHost")
        let first = RemoteModel(demo: false, defaults: defaults)
        first.applyDiscoveredInputs(["devices": [["id": "HDMI_2", "label": "Apple TV"]]])
        first.applyDiscoveredApps(["apps": [["id": "netflix", "title": "Netflix"], ["id": "com.webos.app.hdmi2", "title": "HDMI 2"]]])
        let relaunched = RemoteModel(demo: false, defaults: defaults)
        XCTAssertTrue(relaunched.installedApps.isEmpty, "The live list stays empty until the TV answers")
        XCTAssertEqual(relaunched.lastKnownApps.map(\.id), ["netflix"])
        XCTAssertEqual(relaunched.lastKnownApps.map(\.title), ["Netflix"])
        XCTAssertEqual(relaunched.lastKnownInputs.map(\.id), ["HDMI_2"])
        XCTAssertEqual(relaunched.lastKnownInputs.map(\.title), ["Apple TV"])
    }
}

final class SiriPhraseTests: XCTestCase {
    func testEveryCommandAcceptsViaSoflickBecauseSiriOtherwiseOpensTheAppStore() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents"))
        let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let shortcuts = try XCTUnwrap(metadata["autoShortcuts"] as? [[String: Any]])
        XCTAssertFalse(shortcuts.isEmpty)
        for shortcut in shortcuts {
            let phrases = (shortcut["phraseTemplates"] as? [[String: Any]] ?? []).compactMap { $0["key"] as? String }
            for phrase in phrases where phrase.hasSuffix(" with ${applicationName}") {
                let via = phrase.replacingOccurrences(of: " with ${applicationName}", with: " via ${applicationName}")
                XCTAssertTrue(phrases.contains(via), "\(shortcut["actionIdentifier"] ?? "?") has no \"\(via)\"")
            }
        }
    }
}
