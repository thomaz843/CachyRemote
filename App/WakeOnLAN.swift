import Foundation
import Darwin

enum WakeOnLAN {
    /// Returns six bytes, or an empty array when the input is not a MAC address.
    static func normalizeMAC(_ input: String) -> [UInt8] {
        let hex = input.filter { $0.isHexDigit }
        guard hex.count == 12 else { return [] }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return [] }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    @discardableResult
    static func wake(mac: String, broadcast: String = "255.255.255.255", port: UInt16 = 9) -> Bool {
        let macBytes = normalizeMAC(mac)
        guard macBytes.count == 6 else { return false }

        var packet = [UInt8](repeating: 0xff, count: 6)
        for _ in 0..<16 { packet.append(contentsOf: macBytes) }

        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        var enabled: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_BROADCAST,
                   &enabled, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        let target = broadcast.trimmingCharacters(in: .whitespacesAndNewlines)
        guard inet_pton(AF_INET, target, &address.sin_addr) == 1 else { return false }

        let sent: Int = packet.withUnsafeBytes { buffer in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(descriptor,
                           buffer.baseAddress,
                           buffer.count,
                           0,
                           sockaddrPointer,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == packet.count
    }
}
