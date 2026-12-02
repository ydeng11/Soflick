import XCTest
@testable import WebOSRemote

@MainActor final class LiveKeyboardModelTests: XCTestCase {
    func testFocusOpensOneSessionAndOwnTextUpdatesDoNotResetIt() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true], "focusChanged": true])
        let first = model.keyboardSession
        XCTAssertEqual(first?.target, .tv)
        model.updateLiveText("中文", marked: false)
        model.applyKeyboardStatus(["currentWidget": ["focus": true], "focusChanged": false])
        XCTAssertEqual(model.keyboardSession?.id, first?.id)
        XCTAssertEqual(model.liveDraft, "中文")
        model.applyKeyboardStatus(["currentWidget": ["focus": true], "focusChanged": true])
        XCTAssertNotEqual(model.keyboardSession?.id, first?.id, "Moving to another TV field must not replay the preceding field's draft")
        XCTAssertEqual(model.liveDraft, "")
    }
    func testDismissingTheSheetDoesNotReopenItUntilAnotherFocusEvent() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.closeLiveKeyboard()
        model.applyKeyboardStatus(["currentWidget": ["focus": true], "focusChanged": false])
        XCTAssertNil(model.keyboardSession)
        model.applyKeyboardStatus(["currentWidget": ["focus": false]])
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        XCTAssertNotNil(model.keyboardSession)
        model.disconnect()
        XCTAssertNil(model.keyboardSession, "Background/disconnect must close automatic typing even in the offline preview")
    }
    func testKeyboardButtonResumesTheReportedFieldWithoutSelectingAnApp() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        let first = model.keyboardSession?.id
        model.closeLiveKeyboard()
        model.openTVKeyboard()
        XCTAssertEqual(model.keyboardSession?.target, .tv)
        XCTAssertNotEqual(model.keyboardSession?.id, first)
        XCTAssertEqual(model.liveDraft, "", "Reopening must not replay the previous phone contribution")
    }
    func testMarkedPinyinCannotReplaceTheCommittedDraftOrSubmit() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.updateLiveText("中", marked: false)
        model.updateLiveText("", marked: true)
        model.submitLiveText()
        XCTAssertTrue(model.liveComposing)
        XCTAssertEqual(model.liveDraft, "中")
        XCTAssertFalse(model.liveEnterPending)
        model.updateLiveText("中文", marked: false)
        XCTAssertFalse(model.liveComposing)
        XCTAssertEqual(model.liveDraft, "中文")
    }
    func testOnlyAReportedEditableCompanionFieldCanAutomaticallyOpenTyping() {
        let model = RemoteModel(demo: true)
        model.applyCompanionStatus(.init(appId: TVApp.wren.rawValue, supported: true, pairing: "ready", focusedEditable: false))
        XCTAssertNil(model.keyboardSession)
        model.applyCompanionStatus(.init(appId: TVApp.wren.rawValue, supported: true, pairing: "ready", focusedEditable: true))
        XCTAssertEqual(model.keyboardSession?.target, .companion(.wren))
        model.applyCompanionStatus(.init(appId: TVApp.wren.rawValue, supported: true, pairing: "ready", focusedEditable: false))
        XCTAssertNil(model.keyboardSession)
        model.applyCompanionStatus(.init(appId: TVApp.youTube.rawValue, supported: true, pairing: "ready", focusedEditable: true, mode: "search"))
        XCTAssertNil(model.keyboardSession, "The YouTube search draft does not provide live TV-field input")
    }
    func testForegroundAppChangesCloseTypingBeforeMoreEditsCanBeQueued() {
        let model = RemoteModel(demo: true)
        model.applyForegroundApp(["appId": "netflix"])
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.applyForegroundApp(["appId": "com.webos.app.hdmi1"])
        XCTAssertNil(model.keyboardSession)
        model.updateLiveText("must not send", marked: false)
        XCTAssertEqual(model.liveDraft, "")
    }
}
