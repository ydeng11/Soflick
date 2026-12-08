import XCTest
@testable import RemoteCore

final class LiveTextTests: XCTestCase {
    func testCommittedEditsPreserveUnchangedPrefixAndCountSupplementaryUnicodeOnce() throws {
        let append = try LiveTextEdit(from: "中", to: "中文𠮷")
        XCTAssertEqual(append.deleteCount, 0)
        XCTAssertEqual(append.insert, "文𠮷")
        let middle = try LiveTextEdit(from: "中文𠮷", to: "中间")
        XCTAssertEqual(middle.deleteCount, 2, "Deleting a supplementary character must not remove an extra TV character")
        XCTAssertEqual(middle.insert, "间")
        let clear = try LiveTextEdit(from: "中文𠮷", to: "")
        XCTAssertEqual(clear.deleteCount, 3)
        XCTAssertTrue(clear.insert.isEmpty)
        XCTAssertTrue(try LiveTextEdit(from: "中文", to: "中文").isEmpty)
        XCTAssertThrowsError(try LiveTextEdit(from: "", to: String(repeating: "中", count: 2001)))
    }
}

final class LiveFieldSyncTests: XCTestCase {
    func testFirstEditReplacesTheWholeTVFieldThenOnlyDiffsAreSent() throws {
        var sync = LiveFieldSync()
        XCTAssertEqual(try sync.operations(to: ""), [], "Opening the keyboard alone must not touch the TV field")
        sync.confirm("")
        XCTAssertFalse(sync.replacedField)
        XCTAssertEqual(try sync.operations(to: "cat"), [.replaceAll("cat")], "Hidden earlier text must be overwritten, not appended to")
        sync.confirm("cat")
        XCTAssertEqual(try sync.operations(to: "cats"), [.insert("s")])
        sync.confirm("cats")
        XCTAssertEqual(try sync.operations(to: "car"), [.delete(2), .insert("r")])
        sync.confirm("car")
        XCTAssertEqual(try sync.operations(to: ""), [.delete(3)], "Clearing after the first edit empties the TV field")
        XCTAssertThrowsError(try LiveFieldSync().operations(to: String(repeating: "中", count: 2001)))
    }
}
