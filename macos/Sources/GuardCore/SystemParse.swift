import Foundation

public struct RawInterface: Equatable {
    public var name: String
    public var up: Bool
    public var index: Int?
    public var addresses: [String]

    public init(name: String, up: Bool, index: Int?, addresses: [String]) {
        self.name = name
        self.up = up
        self.index = index
        self.addresses = addresses
    }
}

public struct RouteLine: Equatable {
    public var destination: String
    public var interface: String

    public init(destination: String, interface: String) {
        self.destination = destination
        self.interface = interface
    }
}

public func parseIfconfig(_ text: String) -> [RawInterface] {
    var result: [RawInterface] = []
    var current: RawInterface?
    func flush() {
        if let current { result.append(current) }
    }
    for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = String(rawLine)
        if line.isEmpty { continue }
        if line.hasPrefix("\t") || line.hasPrefix(" ") {
            guard current != nil else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            guard parts.count >= 2 else { continue }
            if parts[0] == "inet", let ip = normalizeIP(parts[1]), parseIPv4(ip) != nil {
                current?.addresses.append(ip)
            } else if parts[0] == "inet6", let ip = normalizeIP(parts[1]), parseIPv6(ip) != nil {
                current?.addresses.append(ip)
            }
        } else if let name = headerName(line) {
            flush()
            current = RawInterface(name: name, up: flagsContainUp(line), index: headerIndex(line), addresses: [])
        }
    }
    flush()
    return result
}

public func parseNetstat(_ text: String) -> [RouteLine] {
    var routes: [RouteLine] = []
    for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let parts = rawLine.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count >= 4, isTrackedDestination(parts[0]) else { continue }
        guard let flagsIndex = parts.indices.first(where: { $0 >= 2 && isRouteFlags(parts[$0]) }) else { continue }
        let interfaceIndex = flagsIndex + 1
        guard interfaceIndex < parts.count, isInterfaceToken(parts[interfaceIndex]) else { continue }
        routes.append(RouteLine(destination: canonicalDestination(parts[0]), interface: parts[interfaceIndex]))
    }
    return routes
}

public func interfaceSnapshots(interfaces: [RawInterface], ipv4Routes: [RouteLine], ipv6Routes: [RouteLine]) -> [InterfaceSnapshot] {
    let v4 = Set(ipv4Routes.filter { $0.destination == "default" }.map(\.interface))
    let split = Set(ipv4Routes.filter { $0.destination == "split" }.map(\.interface))
    let v6 = Set(ipv6Routes.filter { $0.destination == "default" }.map(\.interface))
    return interfaces.map { iface in
        let ipv4 = iface.addresses.filter { parseIPv4($0) != nil && $0 != "0.0.0.0" }
        let ipv6 = iface.addresses.filter { parseIPv6($0) != nil }
        let hasIPv4 = !ipv4.isEmpty
        let tunnel = Policy.isTunnelName(iface.name)
        let linkLocalOnly = tunnel && !hasIPv4 && ipv6.allSatisfy(isIPv6LinkLocal)
        return InterfaceSnapshot(
            name: iface.name,
            index: iface.index,
            isUp: iface.up,
            isUtun: tunnel,
            ownsDefaultV4: v4.contains(iface.name),
            ownsDefaultV6: v6.contains(iface.name),
            ownsSplitDefaultV4: split.contains(iface.name),
            hasIPv4: hasIPv4,
            linkLocalOnly: linkLocalOnly
        )
    }
}

private func isTrackedDestination(_ destination: String) -> Bool {
    destination == "default" || isSplitDestination(destination)
}

private func canonicalDestination(_ destination: String) -> String {
    isSplitDestination(destination) ? "split" : "default"
}

private func isSplitDestination(_ destination: String) -> Bool {
    switch destination.lowercased() {
    case "0/1", "0.0.0.0/1", "128/1", "128.0/1", "128.0.0.0/1":
        return true
    default:
        return false
    }
}

private func headerName(_ line: String) -> String? {
    guard let colon = line.firstIndex(of: ":") else { return nil }
    let name = String(line[..<colon])
    guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
    return name
}

private func flagsContainUp(_ line: String) -> Bool {
    guard let start = line.firstIndex(of: "<"), let end = line[start...].firstIndex(of: ">") else { return false }
    let flags = line[line.index(after: start)..<end].split(separator: ",").map(String.init)
    return flags.contains("UP")
}

private func headerIndex(_ line: String) -> Int? {
    let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
    guard let marker = parts.firstIndex(of: "index"), marker + 1 < parts.count else { return nil }
    return Int(parts[marker + 1])
}

private func isRouteFlags(_ token: String) -> Bool {
    (1...12).contains(token.count) && token.allSatisfy { $0.isASCII && $0.isLetter }
}

private func isInterfaceToken(_ token: String) -> Bool {
    !token.isEmpty && token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
}
