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
}
