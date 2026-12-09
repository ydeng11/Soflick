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
    func testOKReopensDismissedTypingForTheStillFocusedTVField() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.updateLiveText("previous contribution", marked: false)
        model.closeLiveKeyboard()
        model.press(.ok)
        XCTAssertEqual(model.keyboardSession?.target, .tv,
                       "OK on an already reported input must reopen phone typing without needing a new TV focus event")
        XCTAssertEqual(model.liveDraft, "", "Reopening must not replay text already sent to the TV")
        XCTAssertNotEqual(model.notice, "Demo: ENTER", "Reopening typing must not submit the focused browser form")
    }
    func testOKWithoutReportedEditableFocusRemainsAnOrdinaryTVSelection() {
        let model = RemoteModel(demo: true)
        model.press(.ok)
        XCTAssertNil(model.keyboardSession, "A highlighted control is not proof of an editable TV field")
        XCTAssertEqual(model.notice, "Demo: ENTER")
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.closeLiveKeyboard()
        model.applyKeyboardStatus(["currentWidget": ["focus": false]])
        model.press(.ok)
        XCTAssertNil(model.keyboardSession, "An old input focus must not authorize typing after blur")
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
    func testReopenedKeyboardStartsEmptyBecauseFirstEditReplacesTheTVField() {
        let model = RemoteModel(demo: true)
        model.applyKeyboardStatus(["currentWidget": ["focus": true]])
        model.updateLiveText("old search", marked: false)
        model.closeLiveKeyboard()
        model.openTVKeyboard()
        XCTAssertEqual(model.liveDraft, "", "The TV never reports its text, so the new draft overwrites the field instead of appending")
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

@MainActor final class VolumeModelTests: XCTestCase {
    func testVolumeAndMuteStatusFromOldAndNewFirmware() {
        let model = RemoteModel(demo: true)
        model.applyVolumeStatus(["volume": 7, "muted": true])
        XCTAssertEqual(model.volume, 7)
        XCTAssertEqual(model.muted, true)
        model.applyVolumeStatus(["volumeStatus": ["volume": 21, "muteStatus": false, "maxVolume": 100]])
        XCTAssertEqual(model.volume, 21)
        XCTAssertEqual(model.muted, false)
        model.applyVolumeStatus(["volumeStatus": ["volume": -1, "muteStatus": false]])
        XCTAssertNil(model.volume, "An external speaker without a level shows no level")
    }
    func testReceiverAudioShowsNoLevelBecauseTheTVDoesNotOwnIt() {
        // With sound sent to an AV receiver over HDMI ARC, the TV still reports a level but
        // ignores audio/setVolume; only the volume keys reach the receiver over HDMI-CEC.
        let model = RemoteModel(demo: true)
        model.applyVolumeStatus(["volumeStatus": ["volume": 15, "muteStatus": false, "soundOutput": "external_arc"]])
        XCTAssertNil(model.volume, "A receiver's level is not the TV's, so none is shown")
        model.applyVolumeStatus(["volumeStatus": ["volume": 15, "muteStatus": false, "soundOutput": "tv_speaker"]])
        XCTAssertEqual(model.volume, 15, "TV speakers show their level")
        model.applyVolumeStatus(["volumeStatus": ["volume": 15, "soundOutput": "tv_speaker", "adjustVolume": false]])
        XCTAssertNil(model.volume, "A TV that says its volume is not adjustable shows no level")
    }
    func testAVolumeChangeThatOmitsTheOutputKeepsTheReceiverPanel() {
        // Change events can carry only volume and mute. Missing soundOutput is not "TV speakers":
        // showing the TV's count would put an exact slider in front of a receiver that ignores it.
        let model = RemoteModel(demo: true)
        model.applyVolumeStatus(["volumeStatus": ["volume": 15, "muteStatus": false, "soundOutput": "external_arc"]])
        model.applyVolumeStatus(["volumeStatus": ["volume": 16, "muteStatus": false]])
        XCTAssertNil(model.volume, "Still a receiver until the TV says otherwise")
        model.applyVolumeStatus(["volumeStatus": ["volume": 16, "muteStatus": false, "soundOutput": "tv_speaker"]])
        model.applyVolumeStatus(["volumeStatus": ["volume": 17, "muteStatus": false]])
        XCTAssertEqual(model.volume, 17, "Back on TV speakers, level-only events update the level")
    }
    func testOneTapMuteTogglesAndReportsState() {
        let model = RemoteModel(demo: true)
        XCTAssertEqual(model.muted, false)
        model.toggleMute()
        XCTAssertEqual(model.muted, true)
        XCTAssertEqual(model.notice, "Demo: Muted")
        model.toggleMute()
        XCTAssertEqual(model.muted, false)
    }
}
