import Foundation

public struct TunnelPin: Equatable {
    public var name: String?
    public var index: Int?
    public var followDefaultRoute: Bool

    public init(name: String?, index: Int?, followDefaultRoute: Bool) {
        if let name, Policy.isTunnelName(name) {
            self.name = name
        } else {
            self.name = nil
        }
        self.index = index
        self.followDefaultRoute = followDefaultRoute
    }
}

public struct InterfaceSnapshot: Equatable {
    public var name: String
    public var index: Int?
    public var isUp: Bool
    public var isUtun: Bool
    public var ownsDefaultV4: Bool
    public var ownsDefaultV6: Bool
    public var ownsSplitDefaultV4: Bool
    public var hasIPv4: Bool
    public var linkLocalOnly: Bool

    public init(name: String, index: Int?, isUp: Bool, isUtun: Bool, ownsDefaultV4: Bool, ownsDefaultV6: Bool, ownsSplitDefaultV4: Bool = false, hasIPv4: Bool = false, linkLocalOnly: Bool = false) {
        self.name = name
        self.index = index
        self.isUp = isUp
        self.isUtun = isUtun
        self.ownsDefaultV4 = ownsDefaultV4
        self.ownsDefaultV6 = ownsDefaultV6
        self.ownsSplitDefaultV4 = ownsSplitDefaultV4
        self.hasIPv4 = hasIPv4
        self.linkLocalOnly = linkLocalOnly
    }

    public var ownsDefaultRoute: Bool { ownsDefaultV4 || ownsDefaultV6 || ownsSplitDefaultV4 }

    /// A real VPN tunnel. Apple system utuns that only have IPv6 link-local addresses are not candidates.
    public var isVpnCandidate: Bool {
        isUtun && isUp && !linkLocalOnly && (hasIPv4 || ownsDefaultV4 || ownsSplitDefaultV4)
    }
}

public enum VpnPresence: String, Equatable {
    case up = "UP"
    case down = "DOWN"
    case missing = "MISSING"
    case unselected = "UNSELECTED"
}

public struct ReconcileResult: Equatable {
    public var tunnel: String?
    public var vpnState: VpnPresence
    public var pin: TunnelPin
    public var changedPin: Bool
    public var ambiguous: Bool

    public init(tunnel: String?, vpnState: VpnPresence, pin: TunnelPin, changedPin: Bool, ambiguous: Bool) {
        self.tunnel = tunnel
        self.vpnState = vpnState
        self.pin = pin
        self.changedPin = changedPin
        self.ambiguous = ambiguous
    }
}

public func reconcile(pin: TunnelPin, interfaces: [InterfaceSnapshot]) -> ReconcileResult {
    let candidates = interfaces.filter(\.isVpnCandidate)

    func unchanged(_ state: VpnPresence, tunnel: String?, ambiguous: Bool) -> ReconcileResult {
        ReconcileResult(tunnel: tunnel, vpnState: state, pin: pin, changedPin: false, ambiguous: ambiguous)
    }

    func adopt(_ iface: InterfaceSnapshot) -> ReconcileResult {
        let next = TunnelPin(name: iface.name, index: iface.index, followDefaultRoute: pin.followDefaultRoute)
        return ReconcileResult(tunnel: iface.name, vpnState: .up, pin: next, changedPin: next != pin, ambiguous: false)
    }

    func onlyCandidate() -> InterfaceSnapshot? {
        let names = Set(candidates.map(\.name))
        guard names.count == 1 else { return nil }
        return candidates.first { $0.name == names.first }
    }

    guard let pinnedName = pin.name else {
        if let one = onlyCandidate() { return adopt(one) }
        return unchanged(.unselected, tunnel: nil, ambiguous: candidates.count > 1)
    }

    if let match = candidates.first(where: { $0.name == pinnedName }) {
        let indexAgrees = pin.index == nil || match.index == nil || pin.index == match.index
        if indexAgrees {
            var next = pin
            var changed = false
            if pin.index == nil, let index = match.index {
                next.index = index
                changed = true
            }
            return ReconcileResult(tunnel: match.name, vpnState: .up, pin: next, changedPin: changed, ambiguous: false)
        }
        if pin.followDefaultRoute, let replacement = onlyCandidate() {
            return adopt(replacement)
        }
        return unchanged(.missing, tunnel: nil, ambiguous: candidates.count > 1)
    }

    let named = interfaces.first { $0.isUtun && $0.name == pinnedName && !$0.linkLocalOnly }
    if let named, !named.isUp, pin.index == nil || named.index == nil || pin.index == named.index {
        if pin.followDefaultRoute, let replacement = onlyCandidate() {
            return adopt(replacement)
        }
        return unchanged(.down, tunnel: nil, ambiguous: candidates.count > 1)
    }

    if pin.followDefaultRoute, let replacement = onlyCandidate() {
        return adopt(replacement)
    }
    return unchanged(.missing, tunnel: nil, ambiguous: candidates.count > 1)
}
