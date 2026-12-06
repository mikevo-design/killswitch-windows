import Foundation

public func parseIPv4(_ raw: String) -> UInt32? {
    let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return nil }
    var value: UInt32 = 0
    for part in parts {
        guard let number = UInt8(part), String(number) == part else { return nil }
        value = (value << 8) | UInt32(number)
    }
    return value
}

public func parseIPv6(_ raw: String) -> [UInt8]? {
    var text = raw
    if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
    if text.hasPrefix("[") && text.hasSuffix("]") {
        text = String(text.dropFirst().dropLast())
    }
    let halves = text.components(separatedBy: "::")
    guard halves.count <= 2 else { return nil }

    func groups(_ section: String) -> [UInt16]? {
        if section.isEmpty { return [] }
        var parsed: [UInt16] = []
        for part in section.split(separator: ":", omittingEmptySubsequences: false) {
            if part.isEmpty { return nil }
            if part.contains(".") {
                guard let ipv4 = parseIPv4(String(part)) else { return nil }
                parsed.append(UInt16((ipv4 >> 16) & 0xffff))
                parsed.append(UInt16(ipv4 & 0xffff))
            } else {
                guard part.count <= 4, part.allSatisfy({ $0.isASCII && $0.isHexDigit }), let value = UInt16(part, radix: 16) else { return nil }
                parsed.append(value)
            }
        }
        return parsed
    }

    let combined: [UInt16]
    if halves.count == 1 {
        guard let parsed = groups(halves[0]), parsed.count == 8 else { return nil }
        combined = parsed
    } else {
        guard let head = groups(halves[0]), let tail = groups(halves[1]) else { return nil }
        let missing = 8 - head.count - tail.count
        guard missing >= 0 else { return nil }
        combined = head + Array(repeating: 0, count: missing) + tail
        guard combined.count == 8 else { return nil }
    }
    var bytes: [UInt8] = []
    bytes.reserveCapacity(16)
    for group in combined {
        bytes.append(UInt8((group >> 8) & 0xff))
        bytes.append(UInt8(group & 0xff))
    }
    return bytes
}

public func normalizeIP(_ raw: String) -> String? {
    if let ipv4 = parseIPv4(raw) {
        return "\(UInt8((ipv4 >> 24) & 0xff)).\(UInt8((ipv4 >> 16) & 0xff)).\(UInt8((ipv4 >> 8) & 0xff)).\(UInt8(ipv4 & 0xff))"
    }
    var text = raw
    if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
    guard parseIPv6(text) != nil else { return nil }
    return text.lowercased()
}

public func isLoopback(_ ip: String) -> Bool {
    if let value = parseIPv4(ip) {
        return UInt8((value >> 24) & 0xff) == 127
    }
    guard let bytes = parseIPv6(ip) else { return false }
    return bytes == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
}

public func isIPv4LinkLocal(_ ip: String) -> Bool { ipv4Matches(ip, network: "169.254.0.0", prefix: 16) }
public func isIPv4Multicast(_ ip: String) -> Bool { ipv4Matches(ip, network: "224.0.0.0", prefix: 4) }
public func isIPv4Broadcast(_ ip: String) -> Bool { parseIPv4(ip) == 0xffff_ffff }
public func isRFC1918(_ ip: String) -> Bool {
    ipv4Matches(ip, network: "10.0.0.0", prefix: 8)
        || ipv4Matches(ip, network: "172.16.0.0", prefix: 12)
        || ipv4Matches(ip, network: "192.168.0.0", prefix: 16)
}

public func isIPv6LinkLocal(_ ip: String) -> Bool {
    guard let bytes = parseIPv6(ip), bytes.count == 16 else { return false }
    return bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80
}

public func isIPv6Multicast(_ ip: String) -> Bool {
    guard let bytes = parseIPv6(ip) else { return false }
    return bytes[0] == 0xff
}

public func isAlwaysAllowedDestination(_ ip: String) -> Bool {
    isIPv4LinkLocal(ip) || isIPv4Multicast(ip) || isIPv4Broadcast(ip) || isIPv6LinkLocal(ip) || isIPv6Multicast(ip)
}

private func ipv4Matches(_ ip: String, network: String, prefix: Int) -> Bool {
    guard let value = parseIPv4(ip), let base = parseIPv4(network), prefix > 0, prefix < 32 else { return false }
    let mask = UInt32.max << (32 - prefix)
    return (value & mask) == (base & mask)
}
