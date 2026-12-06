import Foundation

public struct ParsedState: Equatable {
    public var interfaceName: String?
    public var proto: String
    public var direction: String
    public var sourceIP: String
    public var sourcePort: Int?
    public var destIP: String
    public var destPort: Int?

    public init(interfaceName: String?, proto: String, direction: String, sourceIP: String, sourcePort: Int?, destIP: String, destPort: Int?) {
        self.interfaceName = interfaceName
        self.proto = proto
        self.direction = direction
        self.sourceIP = sourceIP
        self.sourcePort = sourcePort
        self.destIP = destIP
        self.destPort = destPort
    }
}

public struct KillContext: Equatable {
    public var tunnel: String?
    public var tunnelAddresses: Set<String>
    public var endpoints: Set<String>
    public var allowLocalNetwork: Bool

    public init(tunnel: String?, tunnelAddresses: Set<String>, endpoints: Set<String>, allowLocalNetwork: Bool) {
        self.tunnel = tunnel
        self.tunnelAddresses = Set(tunnelAddresses.compactMap(normalizeIP))
        self.endpoints = Set(endpoints.compactMap(normalizeIP))
        self.allowLocalNetwork = allowLocalNetwork
    }
}

public enum FlowVerdict: Equatable {
    case allow
    case block
}

public func parseStateEndpoint(_ token: String) -> (ip: String, port: Int?)? {
    var text = token.trimmingCharacters(in: .whitespaces)
    if let bracket = text.lastIndex(of: "[") {
        let portText = text[text.index(after: bracket)...].trimmingCharacters(in: CharacterSet(charactersIn: "]"))
        guard let port = Int(portText), (0...65535).contains(port) else { return nil }
        text = String(text[..<bracket])
        guard let ip = normalizeIP(text) else { return nil }
        return (ip, port)
    }
    if let colon = text.lastIndex(of: ":") {
        let left = String(text[..<colon])
        let right = String(text[text.index(after: colon)...])
        if parseIPv4(left) != nil, let port = Int(right), (0...65535).contains(port), let ip = normalizeIP(left) {
            return (ip, port)
        }
    }
    guard let ip = normalizeIP(text) else { return nil }
    return (ip, nil)
}

public func parsePfStateLine(_ line: String) -> ParsedState? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty || trimmed.hasPrefix("[") || trimmed.hasPrefix("age ") || trimmed.hasPrefix("id:") { return nil }
    let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
    guard let arrow = tokens.firstIndex(where: { $0 == "->" || $0 == "<-" }), arrow >= 1, arrow + 1 < tokens.count else { return nil }
    guard let left = parseStateEndpoint(tokens[arrow - 1]), let right = parseStateEndpoint(tokens[arrow + 1]) else { return nil }
    let proto = arrow >= 2 ? tokens[arrow - 2].lowercased() : ""
    let interfaceToken = arrow >= 3 ? tokens[arrow - 3] : nil
    let interfaceName = interfaceToken.flatMap { name -> String? in
        let lowered = name.lowercased()
        if lowered == "all" { return nil }
        return name
    }
    return ParsedState(interfaceName: interfaceName, proto: proto, direction: tokens[arrow], sourceIP: left.ip, sourcePort: left.port, destIP: right.ip, destPort: right.port)
}

public func parsePfStates(_ text: String) -> [ParsedState] {
    text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { parsePfStateLine(String($0)) }
}

public func flowEndpoints(_ state: ParsedState) -> (localIP: String, localPort: Int?, remoteIP: String, remotePort: Int?) {
    if state.direction == "<-" {
        return (state.destIP, state.destPort, state.sourceIP, state.sourcePort)
    }
    return (state.sourceIP, state.sourcePort, state.destIP, state.destPort)
}

public func verdict(_ state: ParsedState, context: KillContext) -> FlowVerdict {
    let flow = flowEndpoints(state)
    if state.interfaceName == "lo0" || isLoopback(flow.localIP) || isLoopback(flow.remoteIP) { return .allow }
    if let tunnel = context.tunnel, state.interfaceName == tunnel { return .allow }
    if context.tunnelAddresses.contains(flow.localIP) { return .allow }
    if context.endpoints.contains(flow.remoteIP) || context.endpoints.contains(flow.localIP) { return .allow }
    let proto = state.proto
    let isDNS = flow.remotePort == 53 && (proto == "tcp" || proto == "udp" || proto == "6" || proto == "17" || proto.isEmpty)
    if isDNS { return .block }
    if isDHCP(localPort: flow.localPort, remotePort: flow.remotePort, proto: proto) { return .allow }
    if isAlwaysAllowedDestination(flow.remoteIP) { return .allow }
    if context.allowLocalNetwork && isRFC1918(flow.remoteIP) { return .allow }
    return .block
}

public func shouldKill(_ state: ParsedState, context: KillContext) -> Bool {
    verdict(state, context: context) == .block
}

/// States for the VPN server that are stuck on the tunnel (or not bound to a physical NIC).
/// Cleared once when rules are loaded so they do not override the new interface-agnostic pass.
public func staleEndpointPairs(states: [ParsedState], tunnel: String?, endpoints: Set<String>) -> [(String, String)] {
    let normalized = Set(endpoints.compactMap(normalizeIP))
    guard !normalized.isEmpty else { return [] }
    var seen: Set<String> = []
    var pairs: [(String, String)] = []
    for state in states {
        let onTunnel = tunnel != nil && state.interfaceName == tunnel
        let floating = state.interfaceName == nil
        guard onTunnel || floating else { continue }
        let flow = flowEndpoints(state)
        guard normalized.contains(flow.localIP) || normalized.contains(flow.remoteIP) else { continue }
        guard normalizeIP(flow.localIP) != nil, normalizeIP(flow.remoteIP) != nil else { continue }
        let key = flow.localIP + " " + flow.remoteIP
        if seen.insert(key).inserted {
            pairs.append((flow.localIP, flow.remoteIP))
        }
    }
    return pairs.sorted { left, right in
        if left.0 == right.0 { return left.1 < right.1 }
        return left.0 < right.0
    }
}

public func leakPairs(states: [ParsedState], context: KillContext) -> [(String, String)] {
    var seen: Set<String> = []
    var pairs: [(String, String)] = []
    for state in states where shouldKill(state, context: context) {
        let flow = flowEndpoints(state)
        guard normalizeIP(flow.localIP) != nil, normalizeIP(flow.remoteIP) != nil else { continue }
        let key = flow.localIP + " " + flow.remoteIP
        if seen.insert(key).inserted {
            pairs.append((flow.localIP, flow.remoteIP))
        }
    }
    return pairs.sorted { left, right in
        if left.0 == right.0 { return left.1 < right.1 }
        return left.0 < right.0
    }
}

private func isDHCP(localPort: Int?, remotePort: Int?, proto: String) -> Bool {
    let udp = proto == "udp" || proto == "17" || proto.isEmpty
    guard udp else { return false }
    if localPort == 68 && remotePort == 67 { return true }
    if localPort == 546 && remotePort == 547 { return true }
    return false
}
