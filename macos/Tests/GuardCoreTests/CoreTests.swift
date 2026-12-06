import XCTest
@testable import GuardCore

final class PolicyRuleTests: XCTestCase {
    func testRejectsInjectionAndNonUnicastAddresses() {
        for name in ["en0", "utun", "utun0; id", "utun0\npass", "utun123456", "UTUN1"] {
            XCTAssertThrowsError(try Policy(tunnel: name, endpointList: "203.0.113.42"))
        }
        for raw in ["1.2.3", "1.2.3.256", "01.2.3.4", "1.2.3.4:443", "1.2.3.4\npass", "127.0.0.1", "0.1.2.3", "224.0.0.1", "255.255.255.255", ""] {
            XCTAssertThrowsError(try Policy.parseEndpointList(raw))
        }
    }

    func testRulesAllowTunnelEndpointLoopbackAndBlockTheRest() throws {
        let policy = try Policy(tunnel: "utun4", endpoints: ["203.0.113.42", "203.0.113.42", "198.51.100.10"], allowLocalNetwork: true)
        let rules = policy.rules
        XCTAssertEqual(policy.endpoints, ["203.0.113.42", "198.51.100.10"])
        assertOrder(rules, earlier: "pass quick on lo0 all no state", later: "port 53")
        assertOrder(rules, earlier: "to 203.0.113.42 flags any keep state", later: "pass out quick on utun4")
        assertOrder(rules, earlier: "to 203.0.113.42 flags any keep state", later: "proto tcp to any port 53")
        assertOrder(rules, earlier: "proto tcp to any port 53", later: "10.0.0.0/8")
        XCTAssertTrue(rules.contains("pass out quick inet proto tcp from any to 198.51.100.10 flags any keep state"))
        XCTAssertTrue(rules.contains("pass out quick inet to 192.168.0.0/16 no state"))
        XCTAssertTrue(rules.contains("pass out quick inet6 to fe80::/10 no state"))
        XCTAssertTrue(rules.contains("block drop out quick all"))
        XCTAssertTrue(rules.contains("port 68 to any port 67"))
        XCTAssertFalse(rules.contains("flush"))
        XCTAssertFalse(rules.contains("route-to"))
        XCTAssertFalse(rules.contains("/etc/pf.conf"))
        XCTAssertFalse(rules.contains(" on en"))
    }

    func testServerPassedOnPhysicalInterfaceWhileDefaultRouteIsTheTunnel() throws {
        let rules = try Policy(tunnel: "utun4", endpoints: ["203.0.113.42"], allowLocalNetwork: true).rules
        let lines = rules.split(separator: "\n").map(String.init)
        let outbound = "pass out quick inet proto tcp from any to 203.0.113.42 flags any keep state"
        let inbound = "pass in quick inet proto tcp from 203.0.113.42 to any flags any keep state"
        XCTAssertTrue(lines.contains(outbound))
        XCTAssertTrue(lines.contains(inbound))
        XCTAssertFalse(outbound.contains(" on "))
        guard let server = lines.firstIndex(of: outbound),
              let tunnel = lines.firstIndex(of: "pass out quick on utun4 all no state"),
              let dns = lines.firstIndex(of: "block drop out quick proto tcp to any port 53"),
              let block = lines.firstIndex(of: "block drop out quick all") else {
            return XCTFail("missing expected rules")
        }
        XCTAssertLessThan(server, tunnel)
        XCTAssertLessThan(server, dns)
        XCTAssertLessThan(dns, block)
        let context = KillContext(tunnel: "utun4", tunnelAddresses: ["198.18.0.1"], endpoints: ["203.0.113.42"], allowLocalNetwork: true)
        let upstream = "en0 tcp 192.168.1.20:54321 -> 203.0.113.42:443       SYN_SENT:CLOSED"
        XCTAssertFalse(shouldKill(parsePfStateLine(upstream)!, context: context))
        let states = [
            parsePfStateLine(upstream)!,
            parsePfStateLine("utun4 tcp 198.18.0.1:40000 -> 203.0.113.42:443       SYN_SENT:CLOSED")!,
            parsePfStateLine("all tcp 192.168.1.20:40001 -> 203.0.113.42:443       SYN_SENT:CLOSED")!,
        ]
        let stale = staleEndpointPairs(states: states, tunnel: "utun4", endpoints: ["203.0.113.42"])
        XCTAssertEqual(stale.map { $0.0 + " " + $0.1 }, ["192.168.1.20 203.0.113.42", "198.18.0.1 203.0.113.42"])
        XCTAssertFalse(leakPairs(states: states, context: context).contains { $0.1 == "203.0.113.42" })
    }

    func testStrictRulesOmitPrivateNetworksAndTunnel() throws {
        let rules = try Policy(tunnel: nil, endpoints: ["203.0.113.7"], allowLocalNetwork: false).rules
        XCTAssertFalse(rules.contains("10.0.0.0/8"))
        XCTAssertFalse(rules.contains("172.16.0.0/12"))
        XCTAssertFalse(rules.contains("192.168.0.0/16"))
        XCTAssertFalse(rules.contains(" on utun"))
        XCTAssertTrue(rules.contains("169.254.0.0/16"))
        XCTAssertTrue(rules.contains("block drop out quick all"))
    }

    func testParentAnchorMustBeActive() {
        XCTAssertTrue(Policy.hasParentAnchor("anchor \"com.apple/*\" all"))
        XCTAssertFalse(Policy.hasParentAnchor("# anchor \"com.apple/*\" all"))
        XCTAssertFalse(Policy.hasParentAnchor("anchor \"other/*\" all"))
        XCTAssertTrue(Policy.anchorIsLoaded("block drop out quick all\n"))
        XCTAssertFalse(Policy.anchorIsLoaded("pass quick on lo0 all no state\n"))
    }

    func testParserFixtureMatchesGeneratedPolicy() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = try String(contentsOf: root.appendingPathComponent("Fixtures/expected.pf"), encoding: .utf8)
        let generated = try Policy(tunnel: "utun4", endpoints: ["203.0.113.42"], allowLocalNetwork: true).rules
        XCTAssertEqual(fixture.trimmingCharacters(in: .whitespacesAndNewlines), generated.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func assertOrder(_ rules: String, earlier: String, later: String) {
        let lines = rules.split(separator: "\n").map(String.init)
        guard let first = lines.firstIndex(where: { $0.contains(earlier) }), let second = lines.firstIndex(where: { $0.contains(later) }) else {
            XCTFail("missing \(earlier) or \(later)")
            return
        }
        XCTAssertLessThan(first, second)
    }
}

final class ReconcileTests: XCTestCase {
    func testUnselectedAdoptsTheOnlyDefaultRouteTunnel() {
        let result = reconcile(pin: pin(nil), interfaces: [
            iface("en0", 6, up: true, utun: false, v4: true),
            iface("utun3", 12, up: true, utun: true, linkLocalOnly: true),
            iface("utun4", 18, up: true, utun: true, v4: true, ipv4: true),
        ])
        XCTAssertEqual(result.tunnel, "utun4")
        XCTAssertEqual(result.vpnState, .up)
        XCTAssertEqual(result.pin.name, "utun4")
        XCTAssertEqual(result.pin.index, 18)
        XCTAssertTrue(result.changedPin)
        XCTAssertFalse(result.ambiguous)
    }

    func testSeveralDefaultRoutesAreNotGuessed() {
        let result = reconcile(pin: pin(nil), interfaces: [
            iface("utun4", 18, up: true, utun: true, v4: true),
            iface("utun5", 19, up: true, utun: true, v6: true),
        ])
        XCTAssertNil(result.tunnel)
        XCTAssertEqual(result.vpnState, .unselected)
        XCTAssertTrue(result.ambiguous)
        XCTAssertFalse(result.changedPin)
    }

    func testExplicitUpTunnelStaysEvenWithoutDefaultRoute() {
        let result = reconcile(pin: pin("utun3", 12), interfaces: [
            iface("utun3", 12, up: true, utun: true),
            iface("utun8", 20, up: true, utun: true, v4: true),
        ])
        XCTAssertEqual(result.tunnel, "utun3")
        XCTAssertEqual(result.vpnState, .up)
        XCTAssertFalse(result.changedPin)
    }

    func testMissingIndexIsRecordedWithoutChangingTrust() {
        let result = reconcile(pin: pin("utun4", nil), interfaces: [iface("utun4", 18, up: true, utun: true)])
        XCTAssertEqual(result.tunnel, "utun4")
        XCTAssertEqual(result.pin.index, 18)
        XCTAssertTrue(result.changedPin)
    }

    func testRecycledNameIsAdoptedOnlyFromTheUniqueDefaultRoute() {
        let recycled = reconcile(pin: pin("utun4", 10), interfaces: [iface("utun4", 21, up: true, utun: true, v4: true)])
        XCTAssertEqual(recycled.tunnel, "utun4")
        XCTAssertEqual(recycled.pin.index, 21)
        XCTAssertEqual(recycled.vpnState, .up)

        let moved = reconcile(pin: pin("utun4", 10), interfaces: [
            iface("utun4", 21, up: true, utun: true),
            iface("utun7", 22, up: true, utun: true, v4: true),
        ])
        XCTAssertNil(moved.tunnel)
        XCTAssertTrue(moved.ambiguous)

        let only = reconcile(pin: pin("utun4", 10), interfaces: [iface("utun4", 21, up: true, utun: true, ipv4: true)])
        XCTAssertEqual(only.tunnel, "utun4")
        XCTAssertEqual(only.pin.index, 21)
        XCTAssertEqual(only.vpnState, .up)
    }

    func testDownTunnelDoesNotMoveUnlessAnotherOwnsTheDefaultRoute() {
        let waiting = reconcile(pin: pin("utun4", 18), interfaces: [iface("utun4", 18, up: false, utun: true)])
        XCTAssertNil(waiting.tunnel)
        XCTAssertEqual(waiting.vpnState, .down)
        XCTAssertFalse(waiting.changedPin)

        let replaced = reconcile(pin: pin("utun4", 18), interfaces: [
            iface("utun4", 18, up: false, utun: true),
            iface("utun6", 24, up: true, utun: true, v4: true),
        ])
        XCTAssertEqual(replaced.tunnel, "utun6")
        XCTAssertEqual(replaced.vpnState, .up)
    }

    func testDisappearedNameFollowsTheOnlyDefaultRoute() {
        let adopted = reconcile(pin: pin("utun4", 18), interfaces: [
            iface("en0", 6, up: true, utun: false, v4: true),
            iface("utun9", 30, up: true, utun: true, v6: true),
        ])
        XCTAssertEqual(adopted.tunnel, "utun9")
        XCTAssertEqual(adopted.pin.name, "utun9")

        let held = reconcile(pin: TunnelPin(name: "utun4", index: 18, followDefaultRoute: false), interfaces: [
            iface("utun9", 30, up: true, utun: true, v4: true),
        ])
        XCTAssertNil(held.tunnel)
        XCTAssertEqual(held.vpnState, .missing)
        XCTAssertEqual(held.pin.name, "utun4")
    }

    func testLinkLocalSystemTunnelsAreNotVpnCandidates() {
        let result = reconcile(pin: pin(nil), interfaces: [
            iface("utun0", 1, up: true, utun: true, v6: true, linkLocalOnly: true),
            iface("utun1", 2, up: true, utun: true, v6: true, linkLocalOnly: true),
            iface("utun5", 5, up: true, utun: true, v6: true, linkLocalOnly: true),
            iface("utun4", 18, up: true, utun: true, ipv4: true),
            iface("en0", 6, up: true, utun: false, v4: true),
        ])
        XCTAssertEqual(result.tunnel, "utun4")
        XCTAssertEqual(result.vpnState, .up)
        XCTAssertFalse(result.ambiguous)
        XCTAssertFalse(iface("utun0", 1, up: true, utun: true, v6: true, linkLocalOnly: true).isVpnCandidate)
        XCTAssertTrue(iface("utun4", 18, up: true, utun: true, ipv4: true).isVpnCandidate)
    }

    func testSplitDefaultRouteMarksTheTunnel() {
        let routes = parseNetstat("""
        Destination        Gateway            Flags        Netif Expire
        default            192.168.1.1        UGSc         en0
        0/1                198.18.0.1         UGSc         utun4
        128.0/1            198.18.0.1         UGSc         utun4
        """)
        XCTAssertEqual(routes.filter { $0.destination == "split" }.map(\.interface), ["utun4", "utun4"])
        let snapshots = interfaceSnapshots(
            interfaces: [RawInterface(name: "utun4", up: true, index: 18, addresses: ["198.18.0.1", "fe80::1"])],
            ipv4Routes: routes,
            ipv6Routes: []
        )
        XCTAssertEqual(snapshots.first?.hasIPv4, true)
        XCTAssertEqual(snapshots.first?.ownsSplitDefaultV4, true)
        XCTAssertEqual(snapshots.first?.linkLocalOnly, false)
        XCTAssertEqual(snapshots.first?.isVpnCandidate, true)
        let systemOnly = interfaceSnapshots(
            interfaces: [RawInterface(name: "utun0", up: true, index: 1, addresses: ["fe80::abcd"])],
            ipv4Routes: [],
            ipv6Routes: [RouteLine(destination: "default", interface: "utun0")]
        )
        XCTAssertEqual(systemOnly.first?.linkLocalOnly, true)
        XCTAssertEqual(systemOnly.first?.isVpnCandidate, false)
    }

    private func pin(_ name: String?, _ index: Int? = nil) -> TunnelPin {
        TunnelPin(name: name, index: index, followDefaultRoute: true)
    }

    private func iface(_ name: String, _ index: Int, up: Bool, utun: Bool, v4: Bool = false, v6: Bool = false, ipv4: Bool? = nil, linkLocalOnly: Bool = false, split: Bool = false) -> InterfaceSnapshot {
        InterfaceSnapshot(
            name: name,
            index: index,
            isUp: up,
            isUtun: utun,
            ownsDefaultV4: v4,
            ownsDefaultV6: v6,
            ownsSplitDefaultV4: split,
            hasIPv4: ipv4 ?? (utun && !linkLocalOnly),
            linkLocalOnly: linkLocalOnly
        )
    }
}

final class StateTests: XCTestCase {
    func testKeepsTunnelEndpointLanAndDhcpAndKillsLeaks() {
        let context = KillContext(tunnel: "utun4", tunnelAddresses: ["10.8.0.2", "fe80::abcd"], endpoints: ["203.0.113.42"], allowLocalNetwork: true)
        XCTAssertFalse(killed("lo0 udp 127.0.0.1:53000 -> 127.0.0.1:53", context))
        XCTAssertFalse(killed("utun4 udp 10.8.0.2:53000 -> 1.1.1.1:53", context))
        XCTAssertFalse(killed("all udp 10.8.0.2:51820 -> 203.0.113.42:51820", context))
        XCTAssertFalse(killed("en0 udp 192.168.1.20:51820 -> 203.0.113.42:51820", context))
        XCTAssertFalse(killed("en0 udp 192.168.1.20:53000 -> 203.0.113.42:53", context))
        XCTAssertTrue(killed("all tcp 17.248.224.1:443 <- 192.168.1.12:49221 ESTABLISHED:ESTABLISHED", context))
        XCTAssertTrue(killed("en0 udp 192.168.1.20:11111 -> 192.168.1.1:53", context))
        XCTAssertFalse(killed("en0 tcp 192.168.1.20:11111 -> 192.168.1.50:445", context))
        XCTAssertFalse(killed("en0 udp 0.0.0.0:68 -> 255.255.255.255:67", context))
        XCTAssertFalse(killed("en0 udp fe80::1%en0[123] -> ff02::fb[5353]", context))
        XCTAssertTrue(killed("en0 tcp 2001:db8::10[111] -> 2606:4700:4700::1111[443]", context))
        XCTAssertFalse(killed("all udp fe80::abcd[53000] -> 2606:4700:4700::1111[53]", context))
    }

    func testPrivateNetworkCanBeRemovedWithoutTouchingLinkLocal() {
        let context = KillContext(tunnel: nil, tunnelAddresses: [], endpoints: ["203.0.113.42"], allowLocalNetwork: false)
        XCTAssertTrue(killed("en0 tcp 192.168.1.20:111 -> 192.168.1.50:445", context))
        XCTAssertFalse(killed("en0 udp 192.168.1.20:68 -> 255.255.255.255:67", context))
        XCTAssertFalse(killed("en0 icmp 192.168.1.20 -> 169.254.1.1", context))
    }

    func testUnparsedLinesAreNotKilled() {
        let pairs = leakPairs(states: parsePfStates("No ALTQ support in kernel\nage 00:01:00\nnot a state\n"), context: KillContext(tunnel: nil, tunnelAddresses: [], endpoints: ["203.0.113.42"], allowLocalNetwork: true))
        XCTAssertTrue(pairs.isEmpty)
    }

    func testLeakPairsAreUnique() {
        let text = """
        all tcp 93.184.216.34:443 <- 192.168.1.12:49221
        all tcp 192.168.1.12:49221 -> 93.184.216.34:443
        all tcp 192.168.1.12:49222 -> 203.0.113.9:80
        """
        let pairs = leakPairs(states: parsePfStates(text), context: KillContext(tunnel: nil, tunnelAddresses: [], endpoints: ["203.0.113.42"], allowLocalNetwork: true))
        XCTAssertEqual(pairs.count, 2)
        XCTAssertTrue(pairs.contains { $0.0 == "192.168.1.12" && $0.1 == "93.184.216.34" })
    }

    private func killed(_ line: String, _ context: KillContext) -> Bool {
        guard let state = parsePfStateLine(line) else {
            XCTFail("did not parse \(line)")
            return false
        }
        return shouldKill(state, context: context)
    }
}

final class ParseAndConfigTests: XCTestCase {
    func testIfconfigAndRoutesIdentifyTheDefaultTunnel() {
        let interfaces = parseIfconfig("""
        lo0: flags=8049<UP,LOOPBACK,RUNNING,MULTICAST> mtu 16384 index 1
        \tinet 127.0.0.1 netmask 0xff000000
        en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500 index 6
        \tinet 192.168.1.20 netmask 0xffffff00 broadcast 192.168.1.255
        \tinet6 fe80::1%en0 prefixlen 64
        utun3: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1500 index 12
        \tinet6 fe80::2%utun3 prefixlen 64
        utun4: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1380 index 18
        \tinet 10.8.0.2 --> 10.8.0.1 netmask 0xffffffff
        utun9: flags=8010<POINTOPOINT,MULTICAST> mtu 1500 index 20

        """)
        XCTAssertEqual(interfaces.map(\.name), ["lo0", "en0", "utun3", "utun4", "utun9"])
        XCTAssertEqual(interfaces.first { $0.name == "utun4" }?.addresses, ["10.8.0.2"])
        XCTAssertEqual(interfaces.first { $0.name == "en0" }?.addresses, ["192.168.1.20", "fe80::1"])
        XCTAssertFalse(interfaces.first { $0.name == "utun9" }?.up ?? true)
        let v4 = parseNetstat("""
        Routing tables

        Internet:
        Destination        Gateway            Flags           Netif Expire
        default            10.8.0.1           UGSc            utun4
        192.168.1           link#6             UCS             en0
        """)
        let v6 = parseNetstat("Destination Gateway Flags Netif\ndefault fe80::abcd%utun4 UGc utun4\n")
        XCTAssertEqual(v4, [RouteLine(destination: "default", interface: "utun4")])
        XCTAssertEqual(v6, [RouteLine(destination: "default", interface: "utun4")])
        let snapshots = interfaceSnapshots(interfaces: interfaces, ipv4Routes: v4, ipv6Routes: v6)
        XCTAssertEqual(snapshots.first { $0.name == "utun4" }?.ownsDefaultV4, true)
        XCTAssertEqual(snapshots.first { $0.name == "utun4" }?.ownsDefaultV6, true)
        XCTAssertEqual(snapshots.first { $0.name == "en0" }?.ownsDefaultRoute, false)
        XCTAssertEqual(snapshots.first { $0.name == "utun3" }?.isUtun, true)
    }

    func testConfigDropsUnsafeValuesAndRoundTrips() {
        let decoded = ConfigText.decode([
            "enabled": "true\n",
            "endpoints": "203.0.113.42\nnot an ip\n198.51.100.8\n",
            "allow-local": "false",
            "pinned-name": "utun4; reboot",
            "pinned-index": "18",
            "follow-default": "false",
            "owner-uid": "501",
        ])
        XCTAssertTrue(decoded.enabled)
        XCTAssertEqual(decoded.endpoints, ["203.0.113.42", "198.51.100.8"])
        XCTAssertFalse(decoded.allowLocalNetwork)
        XCTAssertEqual(decoded.pinnedName, "")
        XCTAssertEqual(decoded.pinnedIndex, 18)
        XCTAssertFalse(decoded.followDefaultRoute)
        XCTAssertEqual(decoded.ownerUid, 501)
        let again = ConfigText.decode(ConfigText.encode(decoded))
        XCTAssertEqual(again, decoded)
    }

    func testAddressClasses() {
        XCTAssertTrue(isIPv6LinkLocal("fe80::1"))
        XCTAssertTrue(isIPv6LinkLocal("febf::"))
        XCTAssertFalse(isIPv6LinkLocal("fec0::"))
        XCTAssertTrue(isIPv6Multicast("ff02::fb"))
        XCTAssertTrue(isRFC1918("172.31.255.255"))
        XCTAssertFalse(isRFC1918("172.32.0.1"))
        XCTAssertTrue(isLoopback("::1"))
        XCTAssertTrue(isIPv4Broadcast("255.255.255.255"))
    }

    func testIpcRoundTripAndLanguageResolution() throws {
        let response = IpcResponse(ok: true, state: "ON", error: "", endpoints: ["203.0.113.42"], tunnel: "utun4", vpnState: "UP", allowLocalNetwork: true, service: true, automatic: true, ambiguous: false, candidates: [IpcCandidate(name: "utun4", up: true, index: 18, defaultRoute: true)], others: ["en0"], monitorError: "", pfEnabled: true, anchorLoaded: true)
        let line = try IpcCodec.encode(response)
        XCTAssertFalse(line.contains("\n"))
        XCTAssertEqual(try IpcCodec.decode(IpcResponse.self, from: line), response)
        XCTAssertEqual(Locales.resolve(preference: "auto", preferredLanguages: ["ru-RU", "en"], supported: ["en", "es", "ru", "zh"]), "ru")
        XCTAssertEqual(Locales.resolve(preference: "auto", preferredLanguages: ["zh-Hans"], supported: ["en", "zh"]), "zh")
        XCTAssertEqual(Locales.resolve(preference: "de", preferredLanguages: ["de"], supported: ["en", "ru"]), "en")
        XCTAssertEqual(Locales.format("VPN: {0} / {1}", ["utun4", "en0"]), "VPN: utun4 / en0")
        let parsed = Locales.parse("<s key=\"a\">A &amp; B</s><s key=\"b\">line\n{0}</s>")
        XCTAssertEqual(parsed["a"], "A & B")
        XCTAssertEqual(parsed["b"], "line\n{0}")
    }

    func testBundledLocalesAgree() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("Sources/KillSwitchMac/locales")
        let english = Locales.parse(try String(contentsOf: directory.appendingPathComponent("en.xml"), encoding: .utf8))
        XCTAssertFalse(english.isEmpty)
        for code in ["en", "ru", "es", "zh"] {
            let table = Locales.parse(try String(contentsOf: directory.appendingPathComponent("\(code).xml"), encoding: .utf8))
            XCTAssertEqual(Set(table.keys), Set(english.keys), code)
            for (key, value) in table {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(code)/\(key)")
                XCTAssertEqual(placeholderSet(value), placeholderSet(english[key] ?? ""), "\(code)/\(key)")
            }
        }
    }

    private func placeholderSet(_ text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: "\\{\\d+\\}") else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }.sorted()
    }
}

private extension Policy {
    init(tunnel: String?, endpointList: String) throws {
        try self.init(tunnel: tunnel, endpoints: Policy.parseEndpointList(endpointList), allowLocalNetwork: true)
    }
}
