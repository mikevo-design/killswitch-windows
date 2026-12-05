import Foundation

public struct Policy: Equatable, Sendable {
    public static let anchor = "com.apple/kill-switch-preview"
    public let tunnel: String
    public let endpoint: String

    public init(tunnel: String, endpoint: String) throws {
        guard tunnel.range(of: #"^utun[0-9]{1,5}$"#, options: .regularExpression) != nil else { throw PolicyError.invalidTunnel }
        let parts = endpoint.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ part in
            guard let byte = UInt8(part) else { return false }
            return String(byte) == part
        }), parts[0] != "0", parts[0] != "127", (UInt8(parts[0]) ?? 255) < 224 else { throw PolicyError.invalidEndpoint }
        self.tunnel = tunnel
        self.endpoint = endpoint
    }

    public var rules: String {
        // Interface negation also covers interfaces added later; no name heuristic.
        // Block rules use quick so evaluation exits the surrounding anchor.
        """
        pass out quick on lo0 all
        pass out quick on \(tunnel) all
        pass out quick inet to \(endpoint) no state
        block drop out quick on ! \(tunnel) all

        """
    }

    public static func hasParentAnchor(_ rules: String) -> Bool {
        rules.split(separator: "\n").contains { line in
            line.trimmingCharacters(in: .whitespaces).hasPrefix("anchor \"com.apple/*\"")
        }
    }
}

public enum PolicyError: Error, LocalizedError {
    case invalidTunnel, invalidEndpoint
    public var errorDescription: String? {
        switch self {
        case .invalidTunnel: return "Select an existing utun interface."
        case .invalidEndpoint: return "Enter the VPN server IPv4 address without a port."
        }
    }
}
