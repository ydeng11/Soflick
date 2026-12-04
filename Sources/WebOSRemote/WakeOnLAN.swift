import Darwin
import Foundation

enum WakeOnLAN {
    static func send(to tv: TVEndpoint, packet: WakePacket) throws {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        defer { close(fd) }

        let target = inet_addr(tv.host)
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        defer { freeifaddrs(interfaces) }
        var current = interfaces
        while let entry = current?.pointee {
            current = entry.ifa_next
            guard entry.ifa_flags & UInt32(IFF_UP | IFF_BROADCAST) == UInt32(IFF_UP | IFF_BROADCAST),
                  let address = entry.ifa_addr, address.pointee.sa_family == AF_INET,
                  let netmask = entry.ifa_netmask, netmask.pointee.sa_family == AF_INET else { continue }
            let local = UnsafeRawPointer(address).load(as: sockaddr_in.self).sin_addr.s_addr
            let mask = UnsafeRawPointer(netmask).load(as: sockaddr_in.self).sin_addr.s_addr
            guard mask != 0, local & mask == target & mask else { continue }

            var index = if_nametoindex(entry.ifa_name)
            guard index != 0, setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout.size(ofValue: index))) == 0 else { continue }

            // Unicast can work with standard iOS signing. Broadcast also reaches adapters
            // that stop answering ARP in standby when the signing profile permits it.
            let unicastSent = sendPacket(packet.data, socket: fd, address: target)
            var enabled: Int32 = 1
            if setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled))) == 0,
               sendPacket(packet.data, socket: fd, address: local | ~mask) { return }
            if unicastSent { return }
            throw RemoteError.message("Wake request failed. Check Wi-Fi and Soflick’s Local Network permission.")
        }
        throw RemoteError.message("Join the same local network as the TV to wake it.")
    }

    static func sendPacket(_ data: Data, socket: Int32, address: in_addr_t, port: UInt16 = 9) -> Bool {
        var destination = sockaddr_in()
        destination.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destination.sin_family = sa_family_t(AF_INET)
        destination.sin_port = port.bigEndian
        destination.sin_addr.s_addr = address
        return withUnsafePointer(to: &destination) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { endpoint in
                data.withUnsafeBytes {
                    sendto(socket, $0.baseAddress, $0.count, 0, endpoint, socklen_t(MemoryLayout<sockaddr_in>.size)) == $0.count
                }
            }
        }
    }
}
