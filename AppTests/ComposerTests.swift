import XCTest
import SwiftUI
@testable import WebOSRemote

@MainActor final class ComposerTests: XCTestCase {
    func testLiveComposerUsesSingleLineFieldWithClearAndKeyboardGo() async throws {
        let appeared = expectation(description: "Native input rendered")
        let host = UIHostingController(rootView: NativeComposer(onChange: { _, _ in }, onSubmit: {}).onAppear { appeared.fulfill() })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        await fulfillment(of: [appeared], timeout: 3)
        host.view.layoutIfNeeded()
        func findField(_ view: UIView) -> UITextField? {
            if let field = view as? UITextField { return field }
            return view.subviews.compactMap(findField).first
        }
        guard let field = findField(host.view) else {
            XCTFail("Live typing needs a compact single-line field instead of a multiline editor")
            return
        }
        XCTAssertEqual(field.returnKeyType, .go, "The keyboard itself completes TV typing")
        XCTAssertEqual(field.clearButtonMode, .whileEditing, "The compact field needs the native clear control")
    }
    func testReturnReportsTheLatestFieldTextBeforeFinishing() {
        var events: [String] = []
        let coordinator = NativeComposer.Coordinator(onChange: { text, _ in events.append(text) }, onSubmit: { events.append("finish") })
        let field = UITextField()
        field.text = "latest edit"
        XCTAssertFalse(coordinator.textFieldShouldReturn(field), "The model waits for the TV acknowledgement before dismissing")
        XCTAssertEqual(events, ["latest edit", "finish"], "Return cannot submit an older draft if editing callbacks are still pending")
    }
    func testLiveReturnConfirmsOnlyAfterPinyinCompositionEnds() {
        var submits = 0
        let coordinator = NativeComposer.Coordinator(onChange: { _, _ in }, onSubmit: { submits += 1 })
        let view = UITextField()
        view.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0))
        XCTAssertFalse(coordinator.textFieldShouldReturn(view))
        XCTAssertEqual(submits, 0, "Choosing an IME candidate must never submit the TV field")
        view.unmarkText()
        XCTAssertFalse(coordinator.textFieldShouldReturn(view))
        XCTAssertEqual(submits, 1)
    }
    func testUIKitMarkedPinyinIsNeverReportedAsCommittedText() async {
        var text = ""
        var marked = false
        let coordinator = NativeComposer.Coordinator { value, composing in text = value; marked = composing }
        let view = UITextField()
        view.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0))
        coordinator.editingChanged(view)
        XCTAssertTrue(marked, "IME candidate selection must disable sending")
        XCTAssertEqual(text, "", "unfinished Pinyin must not be exposed as a committed snapshot")
        view.unmarkText()
        view.text = "中文𠮷"
        coordinator.editingChanged(view)
        XCTAssertFalse(marked)
        XCTAssertEqual(text, "中文𠮷")
    }
    func testDisconnectDiscardsUnapprovedCertificate() async {
        let suite = "soflick-certificate-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = RemoteModel(demo: false, defaults: defaults)
        model.certificate = "unapproved"
        model.disconnect()
        XCTAssertNil(model.certificate)
        XCTAssertFalse(model.ready)
    }
    func testCompositionEndUpdatesSendEligibilityWithoutAnotherEdit() async {
        var marked = true
        var text = ""
        let coordinator = NativeComposer.Coordinator { text = $0; marked = $1 }
        let view = UITextField()
        view.text = "中文"
        coordinator.textFieldDidChangeSelection(view)
        XCTAssertFalse(marked)
        XCTAssertEqual(text, "中文")
    }
    func testInstalledUIPreviewCannotConnectEvenWithoutDemoLaunchArgument() async {
        let model = RemoteModel(demo: false, uiPreview: true)
        XCTAssertTrue(model.demo)
        XCTAssertEqual(model.status, "Demo • no TV connection")
        model.connect()
        XCTAssertTrue(model.ready)
        XCTAssertFalse(model.connecting)
        model.disconnect()
        XCTAssertTrue(model.ready, "Reopening or disconnecting a UI preview must keep controls offline")
        model.press(.up)
        XCTAssertEqual(model.notice, "Demo: UP")
        await model.sendText("中文", marked: false, app: .biliTV)
        XCTAssertEqual(model.notice, "Demo: committed text accepted")
    }
    func testDemoExercisesCommandsWithoutTVOrCredentials() async {
        let model = RemoteModel(demo: true)
        model.press(.ok)
        XCTAssertEqual(model.notice, "Demo: ENTER")
        model.togglePlayback()
        XCTAssertEqual(model.notice, "Demo: Pause")
        model.togglePlayback()
        XCTAssertEqual(model.notice, "Demo: Play")
        model.launch(InstalledApp(id: TVApp.wren.rawValue, title: "Wren"))
        XCTAssertEqual(model.notice, "Demo: Wren")
        await model.sendText("zhong", marked: true, app: .biliTV)
        XCTAssertNotEqual(model.notice, "Demo: committed text accepted")
        await model.sendText("中文𠮷", marked: false, app: .biliTV)
        XCTAssertEqual(model.notice, "Demo: committed text accepted")
    }
}
