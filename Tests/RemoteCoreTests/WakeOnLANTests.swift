import XCTest
@testable import RemoteCore

final class WakeOnLANTests: XCTestCase {
    func testMagicPacketAddressesOnlyTheConfiguredTVAdapter() throws {
        let mac: [UInt8] = [0x02, 0x0B, 0xCD, 0xEF, 0x01, 0x23]
        let expected = Data(Array(repeating: UInt8.max, count: 6) + Array(repeating: mac, count: 16).flatMap { $0 })
        for input in ["02:0b:CD:ef:01:23", "02-0B-CD-EF-01-23", "020BCDEF0123"] {
            XCTAssertEqual(try XCTUnwrap(WakePacket(input)).data, expected)
        }
    }

    func testInvalidOrNonDeviceAddressesCannotEnableWake() {
        for input in ["", "02:03:04:05:06", "02:03:04:05:06:GG", "0:203:04:05:06:07",
                      "00:00:00:00:00:00", "FF:FF:FF:FF:FF:FF", "01:00:5E:00:00:01"] {
            XCTAssertNil(WakePacket(input), input)
        }
    }
}
