import XCTest
@testable import WebOSRemote

final class TVTrustTests: XCTestCase {
    func testFirstCertificateIsHeldForTheAttemptAndSharedWithThePointerSocket() {
        let trust = TVTrust(host: "10.0.0.8", pin: nil) { _ in }
        XCTAssertNil(trust.fingerprint)
        XCTAssertTrue(trust.accepts("first", host: "10.0.0.8", port: 3001))
        XCTAssertEqual(trust.fingerprint, "first")
        XCTAssertTrue(trust.accepts("first", host: "10.0.0.8", port: 3001))
        XCTAssertFalse(trust.accepts("different-pointer", host: "10.0.0.8", port: 3001),
                       "A pointer connection must not silently establish another first-use pin")
        XCTAssertEqual(trust.fingerprint, "first")
    }
    func testSavedCertificateMustMatchBeforeAnyPairingKeyCanBeSent() {
        let trust = TVTrust(host: "10.0.0.8", pin: "saved") { _ in }
        XCTAssertFalse(trust.accepts("changed", host: "10.0.0.8", port: 3001))
        XCTAssertNil(trust.fingerprint, "A rejected certificate must not become the candidate for persistence")
        XCTAssertTrue(trust.accepts("saved", host: "10.0.0.8", port: 3001))
        XCTAssertEqual(trust.fingerprint, "saved")
    }
    func testFirstUseTrustIsRestrictedToTheSelectedTVAndTLSPort() {
        let trust = TVTrust(host: "10.0.0.8", pin: nil) { _ in }
        XCTAssertFalse(trust.accepts("first", host: "10.0.0.7", port: 3001))
        XCTAssertFalse(trust.accepts("first", host: "10.0.0.8", port: 3000))
        XCTAssertNil(trust.fingerprint)
        XCTAssertTrue(trust.accepts("first", host: "10.0.0.8", port: 3001))
    }
    func testConcurrentFirstConnectionsChooseOneCertificateForTheWholeAttempt() {
        let trust = TVTrust(host: "10.0.0.8", pin: nil) { _ in }
        DispatchQueue.concurrentPerform(iterations: 100) { index in
            _ = trust.accepts(index.isMultiple(of: 2) ? "one" : "two", host: "10.0.0.8", port: 3001)
        }
        let chosen = trust.fingerprint!
        XCTAssertTrue(trust.accepts(chosen, host: "10.0.0.8", port: 3001))
        XCTAssertFalse(trust.accepts(chosen == "one" ? "two" : "one", host: "10.0.0.8", port: 3001))
    }
}
