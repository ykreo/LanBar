import Foundation

/// MAC-адрес сетевой карты. Понимает AA:BB:.., AA-BB-.. и AABBCCDDEEFF.
public struct MACAddress: Equatable, Sendable, CustomStringConvertible {
    public let bytes: [UInt8]

    public init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = raw.split(whereSeparator: { $0 == ":" || $0 == "-" }).map(String.init)
        if parts.count == 1, raw.count == 12 {
            let chars = Array(raw)
            parts = stride(from: 0, to: 12, by: 2).map { String(chars[$0...$0 + 1]) }
        }
        let bytes = parts.compactMap { part -> UInt8? in
            // UInt8(_, radix:) принимает «+5», поэтому символы проверяем сами.
            (1...2).contains(part.count) && part.allSatisfy { $0.isASCII && $0.isHexDigit } ? UInt8(part, radix: 16) : nil
        }
        guard parts.count == 6, bytes.count == 6,
              bytes.contains(where: { $0 != 0 }), bytes.contains(where: { $0 != 0xFF }) else { return nil }
        self.bytes = bytes
    }

    public var description: String { bytes.map { String(format: "%02X", $0) }.joined(separator: ":") }

    /// Ищет MAC внутри произвольного текста (команда etherwake, вывод arp).
    public static func find(in text: String) -> MACAddress? {
        let pattern = #"(?<![0-9A-Fa-f:.-])([0-9A-Fa-f]{1,2}[:-]){5}[0-9A-Fa-f]{1,2}(?![0-9A-Fa-f:-])"#
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        return MACAddress(String(text[range]))
    }
}

public enum WakeOnLan {
    public struct SendError: LocalizedError {
        public let code: Int32
        public var errorDescription: String? { String(cString: strerror(code)) }
    }

    /// «Магический пакет»: 6 байт FF и 16 повторов MAC.
    public static func magicPacket(for mac: MACAddress) -> [UInt8] {
        [UInt8](repeating: 0xFF, count: 6) + (0..<16).flatMap { _ in mac.bytes }
    }

    struct Target: Equatable { let address: in_addr_t; let interface: UInt32
        static func == (a: Target, b: Target) -> Bool { a.address == b.address && a.interface == b.interface }
    }

    /// Широковещательные адреса всех активных сетей Mac (Wi-Fi, кабель), без VPN и loopback.
    static func targets() -> [Target] {
        var result: [Target] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var item = list
        while let current = item {
            defer { item = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_BROADCAST != 0, flags & IFF_LOOPBACK == 0,
                  let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let broadcast = current.pointee.ifa_dstaddr else { continue }
            let ip = broadcast.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            let index = if_nametoindex(current.pointee.ifa_name)
            // Два варианта адреса: сетевой (x.x.x.255) и общий 255.255.255.255.
            result.append(Target(address: ip, interface: index))
            result.append(Target(address: INADDR_BROADCAST.bigEndian, interface: index))
        }
        return result
    }

    /// Отправляет сигнал включения во все локальные сети. Ошибка — только если не ушёл ни один пакет.
    @discardableResult
    public static func send(to mac: MACAddress, repeats: Int = 3) throws -> Int {
        let packet = magicPacket(for: mac)
        var sent = 0
        var lastError: Int32 = ENETUNREACH
        let targets = targets()
        for round in 0..<max(repeats, 1) {
            if round > 0 { usleep(100_000) }
            for target in targets {
                for port in [UInt16(9), 7] {
                    if let code = sendOne(packet, to: target, port: port) { lastError = code } else { sent += 1 }
                }
            }
        }
        guard sent > 0 else { throw SendError(code: lastError) }
        return sent
    }

    /// nil — успех, иначе errno.
    private static func sendOne(_ packet: [UInt8], to target: Target, port: UInt16) -> Int32? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return errno }
        defer { close(fd) }
        var on: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size)) == 0 else { return errno }
        var index = target.interface
        guard setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size)) == 0 else { return errno }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = target.address
        let count = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return count == packet.count ? nil : errno
    }
}
