import Darwin
import Foundation
import GuardCore

enum SupportPath {
    static let directory = "/Library/Application Support/Kill Switch"
    static let socket = "/var/run/design.mikevo.killswitch.sock"
}

struct CommandResult {
    var status: Int32
    var output: String
}

func runCommand(_ path: String, _ arguments: [String], input: Data? = nil) -> CommandResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let output = Pipe()
    let inputPipe = Pipe()
    process.standardOutput = output
    process.standardError = output
    process.standardInput = inputPipe
    do {
        try process.run()
    } catch {
        return CommandResult(status: 1, output: error.localizedDescription)
    }
    if let input {
        do { try inputPipe.fileHandleForWriting.write(contentsOf: input) } catch { }
    }
    do { try inputPipe.fileHandleForWriting.close() } catch { }
    let killer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
    killer.schedule(deadline: .now() + 25)
    killer.setEventHandler {
        if process.isRunning { process.terminate() }
    }
    killer.resume()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    killer.cancel()
    return CommandResult(status: process.terminationStatus, output: String(data: data, encoding: .utf8) ?? "")
}

func oneLine(_ text: String) -> String {
    let flat = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if flat.count <= 400 { return flat }
    return String(flat.prefix(400))
}

func helperLog(_ message: String) {
    fputs("killswitch: \(message)\n", stderr)
    fflush(stderr)
}

func loadConfig() -> GuardConfig {
    var files: [String: String] = [:]
    let directory = URL(fileURLWithPath: SupportPath.directory, isDirectory: true)
    for name in ["enabled", "endpoints", "allow-local", "pinned-name", "pinned-index", "follow-default", "owner-uid"] {
        files[name] = (try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }
    return ConfigText.decode(files)
}

func saveConfig(_ config: GuardConfig) throws {
    let directory = URL(fileURLWithPath: SupportPath.directory, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (name, text) in ConfigText.encode(config) {
        let destination = directory.appendingPathComponent(name)
        let pending = directory.appendingPathComponent(name + ".pending")
        try Data(text.utf8).write(to: pending, options: .atomic)
        if rename(pending.path, destination.path) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        _ = chmod(destination.path, 0o644)
    }
}

struct SystemView {
    var snapshots: [InterfaceSnapshot]
    var interfaces: [RawInterface]
}

func readSystem() -> SystemView {
    let interfaces = parseIfconfig(runCommand("/sbin/ifconfig", ["-a"]).output)
    let routes4 = parseNetstat(runCommand("/usr/sbin/netstat", ["-rn", "-f", "inet"]).output)
    let routes6 = parseNetstat(runCommand("/usr/sbin/netstat", ["-rn", "-f", "inet6"]).output)
    return SystemView(snapshots: interfaceSnapshots(interfaces: interfaces, ipv4Routes: routes4, ipv6Routes: routes6), interfaces: interfaces)
}

func packetFilterEnabled() -> Bool {
    runCommand("/sbin/pfctl", ["-s", "info"]).output.contains("Status: Enabled")
}

func enablePacketFilter() -> CommandResult {
    if packetFilterEnabled() { return CommandResult(status: 0, output: "") }
    let result = runCommand("/sbin/pfctl", ["-e"])
    if result.status == 0 || result.output.lowercased().contains("already enabled") {
        return CommandResult(status: 0, output: result.output)
    }
    return result
}

func anchorLoaded() -> Bool {
    Policy.anchorIsLoaded(runCommand("/sbin/pfctl", ["-a", Policy.anchor, "-sr"]).output)
}

func parentAnchorPresent() -> Bool {
    Policy.hasParentAnchor(runCommand("/sbin/pfctl", ["-sr"]).output)
}

func loadAnchor(_ rules: String) -> String? {
    let data = Data(rules.utf8)
    let check = runCommand("/sbin/pfctl", ["-n", "-f", "-"], input: data)
    if check.status != 0 { return check.output.isEmpty ? "KS:firewallError" : oneLine(check.output) }
    let loaded = runCommand("/sbin/pfctl", ["-a", Policy.anchor, "-f", "-"], input: data)
    if loaded.status != 0 { return loaded.output.isEmpty ? "KS:firewallError" : oneLine(loaded.output) }
    return nil
}

func flushAnchor() {
    _ = runCommand("/sbin/pfctl", ["-a", Policy.anchor, "-F", "rules"])
}

func killLeakStates(tunnel: String?, interfaces: [RawInterface], endpoints: [String], allowLocalNetwork: Bool) -> String? {
    let addresses = interfaces.first { $0.name == tunnel }?.addresses ?? []
    let context = KillContext(tunnel: tunnel, tunnelAddresses: Set(addresses), endpoints: Set(endpoints), allowLocalNetwork: allowLocalNetwork)
    let listed = runCommand("/sbin/pfctl", ["-ss"])
    if listed.status != 0 { return "KS:firewallError" }
    let pairs = leakPairs(states: parsePfStates(listed.output), context: context)
    killStatePairs(pairs)
    return nil
}

func resetStaleEndpointStates(tunnel: String?, endpoints: [String]) -> String? {
    let listed = runCommand("/sbin/pfctl", ["-ss"])
    if listed.status != 0 { return "KS:firewallError" }
    let pairs = staleEndpointPairs(states: parsePfStates(listed.output), tunnel: tunnel, endpoints: Set(endpoints))
    killStatePairs(pairs)
    return nil
}

private func killStatePairs(_ pairs: [(String, String)]) {
    for pair in pairs.prefix(40) {
        _ = runCommand("/sbin/pfctl", ["-k", pair.0, "-k", pair.1])
    }
}

final class Controller {
    static let shared = Controller()
    private let queue = DispatchQueue(label: "design.mikevo.killswitch.helper")
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let lock = NSLock()
    private var snapshot = IpcResponse(ok: true, state: "UNKNOWN", error: "", endpoints: [], tunnel: "", vpnState: VpnPresence.unselected.rawValue, allowLocalNetwork: true, service: true, automatic: false, ambiguous: false, candidates: [], others: [], monitorError: "", pfEnabled: false, anchorLoaded: false)
    private var appliedRules: String?
    private var reported = ""
    private var timer: DispatchSourceTimer?

    private init() {
        queue.setSpecific(key: queueKey, value: 1)
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.3, repeating: 2.0)
        timer.setEventHandler { [weak self] in self?.refresh() }
        timer.resume()
        self.timer = timer
        queue.async { [weak self] in self?.refresh() }
    }

    func current() -> IpcResponse {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    func perform(_ body: () -> IpcResponse) -> IpcResponse {
        if DispatchQueue.getSpecific(key: queueKey) != nil { return body() }
        return queue.sync(execute: body)
    }

    func handle(_ request: IpcRequest) -> IpcResponse {
        switch request.cmd {
        case "status":
            return current()
        case "off":
            return disable()
        case "on":
            return enable(request)
        default:
            return reject("KS:firewallError")
        }
    }

    private func refresh() {
        var config = loadConfig()
        let system = readSystem()
        var decision = reconcile(pin: config.pin, interfaces: system.snapshots)
        if config.enabled && decision.changedPin {
            config.pinnedName = decision.pin.name ?? ""
            config.pinnedIndex = decision.pin.index
            do { try saveConfig(config) } catch { helperLog("could not store the new tunnel name") }
            decision = reconcile(pin: config.pin, interfaces: system.snapshots)
        }
        _ = apply(config: config, system: system, decision: decision)
    }

    private func enable(_ request: IpcRequest) -> IpcResponse {
        var config = loadConfig()
        let endpoints = resolvedEndpoints(request.endpoints, saved: config.endpoints)
        if !endpoints.error.isEmpty { return reject(endpoints.error) }
        config.endpoints = endpoints.endpoints
        if let allowLocalNetwork = request.allowLocalNetwork {
            config.allowLocalNetwork = allowLocalNetwork
        }
        let system = readSystem()
        if let tunnel = request.tunnel {
            if tunnel.isEmpty {
                config.pinnedName = ""
                config.pinnedIndex = nil
            } else if !Policy.isTunnelName(tunnel) {
                return reject("KS:selectVpn")
            } else if let snap = system.snapshots.first(where: { $0.name == tunnel }), snap.isVpnCandidate {
                config.pinnedName = tunnel
                config.pinnedIndex = snap.index
            } else {
                return reject("KS:selectVpn")
            }
        }
        let decision = reconcile(pin: config.pin, interfaces: system.snapshots)
        if decision.vpnState != .up || decision.tunnel == nil {
            return reject(decision.ambiguous ? "KS:ambiguousVpn" : "KS:selectVpn")
        }
        config.enabled = true
        if decision.changedPin {
            config.pinnedName = decision.pin.name ?? ""
            config.pinnedIndex = decision.pin.index
        }
        do { try saveConfig(config) } catch { return reject("KS:firewallError") }
        return apply(config: config, system: system, decision: reconcile(pin: config.pin, interfaces: system.snapshots))
    }

    private func disable() -> IpcResponse {
        var config = loadConfig()
        config.enabled = false
        do { try saveConfig(config) } catch { helperLog("could not store the disabled state") }
        flushAnchor()
        appliedRules = nil
        let system = readSystem()
        let decision = reconcile(pin: config.pin, interfaces: system.snapshots)
        let loaded = anchorLoaded()
        let problem = loaded ? "KS:firewallError" : ""
        let response = describe(config: config, system: system, decision: decision, state: loaded ? "DEGRADED" : "OFF", monitor: problem, pfEnabled: packetFilterEnabled(), anchorLoaded: loaded)
        publish(response)
        note("off")
        return response
    }

    private func apply(config: GuardConfig, system: SystemView, decision: ReconcileResult) -> IpcResponse {
        if !config.enabled {
            if anchorLoaded() { flushAnchor() }
            appliedRules = nil
            let loaded = anchorLoaded()
            let problem = loaded ? "KS:firewallError" : ""
            let response = describe(config: config, system: system, decision: decision, state: loaded ? "DEGRADED" : "OFF", monitor: problem, pfEnabled: packetFilterEnabled(), anchorLoaded: loaded)
            publish(response)
            return response
        }
        guard !config.endpoints.isEmpty else {
            let response = describe(config: config, system: system, decision: decision, state: "DEGRADED", monitor: "KS:needIp", pfEnabled: packetFilterEnabled(), anchorLoaded: anchorLoaded())
            publish(response)
            return response
        }
        let enabled = enablePacketFilter()
        if enabled.status != 0 {
            let response = describe(config: config, system: system, decision: decision, state: "DEGRADED", monitor: enabled.output.isEmpty ? "KS:firewallError" : oneLine(enabled.output), pfEnabled: false, anchorLoaded: false)
            publish(response)
            return response
        }
        guard parentAnchorPresent() else {
            let response = describe(config: config, system: system, decision: decision, state: "DEGRADED", monitor: "KS:pfAnchor", pfEnabled: true, anchorLoaded: false)
            publish(response)
            return response
        }
        let rules: String
        do {
            rules = try Policy(tunnel: decision.tunnel, endpoints: config.endpoints, allowLocalNetwork: config.allowLocalNetwork).rules
        } catch {
            let response = describe(config: config, system: system, decision: decision, state: "DEGRADED", monitor: "KS:firewallError", pfEnabled: true, anchorLoaded: anchorLoaded())
            publish(response)
            return response
        }
        var monitor = ""
        if appliedRules != rules || !anchorLoaded() {
            if let failure = loadAnchor(rules) {
                monitor = failure.hasPrefix("KS:") ? failure : "KS:firewallError"
                helperLog("rule load failed: \(failure)")
            } else {
                appliedRules = rules
                note("rules \(decision.vpnState.rawValue) \(decision.tunnel ?? "no-tunnel")")
                _ = resetStaleEndpointStates(tunnel: decision.tunnel, endpoints: config.endpoints)
            }
        }
        var loaded = anchorLoaded()
        if loaded && monitor.isEmpty {
            if let failure = killLeakStates(tunnel: decision.tunnel, interfaces: system.interfaces, endpoints: config.endpoints, allowLocalNetwork: config.allowLocalNetwork) {
                monitor = failure
                loaded = anchorLoaded()
            }
        } else if !loaded && monitor.isEmpty {
            monitor = "KS:firewallError"
        }
        let pfOn = packetFilterEnabled()
        let healthy = monitor.isEmpty && loaded && pfOn
        let response = describe(config: config, system: system, decision: decision, state: healthy ? "ON" : "DEGRADED", monitor: monitor, pfEnabled: pfOn, anchorLoaded: loaded)
        publish(response)
        return response
    }

    private func describe(config: GuardConfig, system: SystemView, decision: ReconcileResult, state: String, monitor: String, pfEnabled: Bool, anchorLoaded: Bool) -> IpcResponse {
        let candidates = system.snapshots.filter(\.isVpnCandidate).map { interface in
            IpcCandidate(name: interface.name, up: interface.isUp, index: interface.index ?? -1, defaultRoute: interface.ownsDefaultV4 || interface.ownsSplitDefaultV4)
        }
        let others = system.interfaces.filter { $0.up && $0.name != "lo0" && !Policy.isTunnelName($0.name) }.map(\.name)
        let shownTunnel = decision.tunnel ?? ""
        return IpcResponse(
            ok: monitor.isEmpty,
            state: state,
            error: monitor,
            endpoints: config.endpoints,
            tunnel: shownTunnel,
            vpnState: decision.vpnState.rawValue,
            allowLocalNetwork: config.allowLocalNetwork,
            service: true,
            automatic: config.enabled && config.followDefaultRoute,
            ambiguous: decision.ambiguous,
            candidates: candidates,
            others: others,
            monitorError: monitor,
            pfEnabled: pfEnabled,
            anchorLoaded: anchorLoaded
        )
    }

    private func reject(_ code: String) -> IpcResponse {
        var response = current()
        response.ok = false
        response.error = code
        response.service = true
        return response
    }

    private func resolvedEndpoints(_ requested: [String]?, saved: [String]) -> (endpoints: [String], error: String) {
        if let requested {
            if requested.isEmpty { return ([], "KS:needIp") }
            var accepted: [String] = []
            for endpoint in requested {
                if !Policy.isEndpoint(endpoint) { return ([], "KS:invalidIp:\(endpoint)") }
                if !accepted.contains(endpoint) { accepted.append(endpoint) }
            }
            return (accepted, "")
        }
        if saved.isEmpty { return ([], "KS:needIp") }
        return (saved, "")
    }

    private func publish(_ response: IpcResponse) {
        lock.lock()
        snapshot = response
        lock.unlock()
    }

    private func note(_ message: String) {
        if reported == message { return }
        reported = message
        helperLog(message)
    }
}
