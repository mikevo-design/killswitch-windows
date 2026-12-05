import Foundation

public enum PolicyError: Error, Equatable {
    case invalidTunnel
    case invalidEndpoint(String)
    case needEndpoint
}

public struct Policy: Equatable {
    public static let anchor = "com.apple/killswitch"
    public static let recoverAnchor = "com.apple/killswitch"

    public let tunnel: String?
    public let endpoints: [String]
    public let allowLocalNetwork: Bool

    public init(tunnel: String?, endpoints: [String], allowLocalNetwork: Bool) throws {
        if let tunnel, !tunnel.isEmpty {
            guard Self.isTunnelName(tunnel) else { throw PolicyError.invalidTunnel }
            self.tunnel = tunnel
        } else {
            self.tunnel = nil
        }
        guard !endpoints.isEmpty else { throw PolicyError.needEndpoint }
        var accepted: [String] = []
        for endpoint in endpoints {
            guard Self.isEndpoint(endpoint) else { throw PolicyError.invalidEndpoint(endpoint) }
            if !accepted.contains(endpoint) { accepted.append(endpoint) }
        }
        self.endpoints = accepted
        self.allowLocalNetwork = allowLocalNetwork
    }

    public static func isTunnelName(_ name: String) -> Bool {
        guard name.hasPrefix("utun") else { return false }
        let digits = name.dropFirst(4)
        guard (1...5).contains(digits.count) else { return false }
        return digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    public static func isEndpoint(_ raw: String) -> Bool {
        guard let value = parseIPv4(raw) else { return false }
        let first = UInt8((value >> 24) & 0xff)
        return first != 0 && first != 127 && first < 224
    }

    public static func parseEndpointList(_ raw: String) throws -> [String] {
        var accepted: [String] = []
        for part in raw.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }) {
            let token = String(part)
            guard isEndpoint(token) else { throw PolicyError.invalidEndpoint(token) }
            if !accepted.contains(token) { accepted.append(token) }
        }
        guard !accepted.isEmpty else { throw PolicyError.needEndpoint }
        return accepted
    }

    public var rules: String {
        var lines = [
            "# Kill Switch anchor \(Self.anchor). Loaded only into that anchor.",
            "pass quick on lo0 all no state",
        ]
        if let tunnel {
            lines.append("pass out quick on \(tunnel) all no state")
        }
        lines.append("pass out quick inet proto udp from any port 68 to any port 67 no state")
        lines.append("pass out quick inet6 proto udp from any port 546 to any port 547 no state")
        lines.append("block drop out quick proto tcp to any port 53")
        lines.append("block drop out quick proto udp to any port 53")
        for endpoint in endpoints {
            lines.append("pass out quick inet to \(endpoint) no state")
        }
        lines.append("pass out quick inet to 169.254.0.0/16 no state")
        lines.append("pass out quick inet to 224.0.0.0/4 no state")
        lines.append("pass out quick inet to 255.255.255.255 no state")
        lines.append("pass out quick inet6 to fe80::/10 no state")
        lines.append("pass out quick inet6 to ff00::/8 no state")
        if allowLocalNetwork {
            lines.append("pass out quick inet to 10.0.0.0/8 no state")
            lines.append("pass out quick inet to 172.16.0.0/12 no state")
            lines.append("pass out quick inet to 192.168.0.0/16 no state")
        }
        lines.append("block drop out quick all")
        lines.append("")
        return lines.joined(separator: "\n")
    }

    public static func hasParentAnchor(_ rules: String) -> Bool {
        rules.split(separator: "\n").contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("anchor \"com.apple/*\"")
        }
    }

    public static func anchorIsLoaded(_ rules: String) -> Bool {
        rules.contains("block drop out quick all")
    }
}
