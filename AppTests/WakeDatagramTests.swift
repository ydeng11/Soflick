import Darwin
import XCTest
@testable import WebOSRemote

final class WakeDatagramTests: XCTestCase {
    func testSenderDeliversTheMagicPacketAsOneUDPDatagram() throws {
        let listener = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        XCTAssertGreaterThanOrEqual(listener, 0)
        defer { close(listener) }
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(local.sin_len)
        try withUnsafeMutablePointer(to: &local) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                guard Darwin.bind(listener, address, length) == 0,
                      getsockname(listener, address, &length) == 0 else { throw POSIXError(.EADDRNOTAVAIL) }
            }
        }
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        XCTAssertEqual(setsockopt(listener, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))), 0)
        let sender = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        defer { close(sender) }
        let packet = try XCTUnwrap(WakePacket("02:11:22:33:44:55"))
        XCTAssertTrue(WakeOnLAN.sendPacket(packet.data, socket: sender, address: local.sin_addr.s_addr, port: UInt16(bigEndian: local.sin_port)))
        var bytes = [UInt8](repeating: 0, count: 1500)
        let size = recv(listener, &bytes, bytes.count, 0)
        XCTAssertEqual(size, 102)
        XCTAssertEqual(Data(bytes.prefix(max(0, size))), packet.data)
    }
}
