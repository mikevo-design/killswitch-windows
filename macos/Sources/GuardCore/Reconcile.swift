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

    public init(name: String, index: Int?, isUp: Bool, isUtun: Bool, ownsDefaultV4: Bool, ownsDefaultV6: Bool) {
        self.name = name
        self.index = index
        self.isUp = isUp
        self.isUtun = isUtun
        self.ownsDefaultV4 = ownsDefaultV4
        self.ownsDefaultV6 = ownsDefaultV6
    }

    public var ownsDefaultRoute: Bool { ownsDefaultV4 || ownsDefaultV6 }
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
    let defaults = defaultRouteUtuns(interfaces)

    func unchanged(_ state: VpnPresence, tunnel: String?, ambiguous: Bool) -> ReconcileResult {
        ReconcileResult(tunnel: tunnel, vpnState: state, pin: pin, changedPin: false, ambiguous: ambiguous)
    }

    func adopt(_ iface: InterfaceSnapshot) -> ReconcileResult {
        let next = TunnelPin(name: iface.name, index: iface.index, followDefaultRoute: pin.followDefaultRoute)
        return ReconcileResult(tunnel: iface.name, vpnState: .up, pin: next, changedPin: next != pin, ambiguous: false)
    }

    func uniqueDefault(excluding name: String? = nil) -> InterfaceSnapshot? {
        let matches = defaults.filter { name == nil || $0.name != name }
        let names = Set(matches.map(\.name))
        guard names.count == 1 else { return nil }
        return matches.first { $0.name == names.first }
    }

    guard let pinnedName = pin.name else {
        if let one = uniqueDefault() { return adopt(one) }
        return unchanged(.unselected, tunnel: nil, ambiguous: Set(defaults.map(\.name)).count > 1)
    }

    let match = interfaces.first { $0.isUtun && $0.name == pinnedName }
    if let match {
        let indexAgrees = pin.index == nil || match.index == nil || pin.index == match.index
        if indexAgrees && match.isUp {
            var next = pin
            var changed = false
            if pin.index == nil, let index = match.index {
                next.index = index
                changed = true
            }
            return ReconcileResult(tunnel: match.name, vpnState: .up, pin: next, changedPin: changed, ambiguous: false)
        }
        if indexAgrees && !match.isUp {
            if pin.followDefaultRoute, let replacement = uniqueDefault(excluding: match.name) {
                return adopt(replacement)
            }
            return unchanged(.down, tunnel: nil, ambiguous: Set(defaults.map(\.name)).count > 1)
        }
        if pin.followDefaultRoute, let replacement = uniqueDefault() {
            return adopt(replacement)
        }
        return unchanged(.missing, tunnel: nil, ambiguous: Set(defaults.map(\.name)).count > 1)
    }

    if pin.followDefaultRoute, let replacement = uniqueDefault() {
        return adopt(replacement)
    }
    return unchanged(.missing, tunnel: nil, ambiguous: Set(defaults.map(\.name)).count > 1)
}

private func defaultRouteUtuns(_ interfaces: [InterfaceSnapshot]) -> [InterfaceSnapshot] {
    interfaces.filter { $0.isUtun && $0.isUp && $0.ownsDefaultRoute }
}
