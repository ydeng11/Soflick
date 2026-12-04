import Foundation

struct WakePacket {
    let data: Data
    var address: String { data[6..<12].map { String(format: "%02X", $0) }.joined(separator: ":") }

    init?(_ address: String) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [Substring]
        if text.count == 12 {
            pairs = stride(from: 0, to: 12, by: 2).map { text.dropFirst($0).prefix(2) }
        } else {
            pairs = text.split(separator: text.contains(":") ? ":" : "-", omittingEmptySubsequences: false)
        }
        guard pairs.count == 6, pairs.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }) else { return nil }
        let mac = pairs.compactMap { UInt8($0, radix: 16) }
        guard mac.count == 6, mac[0] & 1 == 0, mac.contains(where: { $0 != 0 }) else { return nil }
        data = Data(Array(repeating: UInt8.max, count: 6) + Array(repeating: mac, count: 16).flatMap { $0 })
    }
}
