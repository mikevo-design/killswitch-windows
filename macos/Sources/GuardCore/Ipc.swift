import Foundation

public struct IpcRequest: Codable, Equatable {
    public var cmd: String
    public var endpoints: [String]?
    public var allowLocalNetwork: Bool?
    public var tunnel: String?

    public init(cmd: String, endpoints: [String]? = nil, allowLocalNetwork: Bool? = nil, tunnel: String? = nil) {
        self.cmd = cmd
        self.endpoints = endpoints
        self.allowLocalNetwork = allowLocalNetwork
        self.tunnel = tunnel
    }
}

public struct IpcCandidate: Codable, Equatable {
    public var name: String
    public var up: Bool
    public var index: Int
    public var defaultRoute: Bool

    public init(name: String, up: Bool, index: Int, defaultRoute: Bool) {
        self.name = name
        self.up = up
        self.index = index
        self.defaultRoute = defaultRoute
    }
}

public struct IpcResponse: Codable, Equatable {
    public var ok: Bool
    public var state: String
    public var error: String
    public var endpoints: [String]
    public var tunnel: String
    public var vpnState: String
    public var allowLocalNetwork: Bool
    public var service: Bool
    public var automatic: Bool
    public var ambiguous: Bool
    public var candidates: [IpcCandidate]
    public var others: [String]
    public var monitorError: String
    public var pfEnabled: Bool
    public var anchorLoaded: Bool

    public init(ok: Bool, state: String, error: String, endpoints: [String], tunnel: String, vpnState: String, allowLocalNetwork: Bool, service: Bool, automatic: Bool, ambiguous: Bool, candidates: [IpcCandidate], others: [String], monitorError: String, pfEnabled: Bool, anchorLoaded: Bool) {
        self.ok = ok
        self.state = state
        self.error = error
        self.endpoints = endpoints
        self.tunnel = tunnel
        self.vpnState = vpnState
        self.allowLocalNetwork = allowLocalNetwork
        self.service = service
        self.automatic = automatic
        self.ambiguous = ambiguous
        self.candidates = candidates
        self.others = others
        self.monitorError = monitorError
        self.pfEnabled = pfEnabled
        self.anchorLoaded = anchorLoaded
    }

    public static func serviceMissing() -> IpcResponse {
        IpcResponse(ok: false, state: "UNKNOWN", error: "KS:serviceMissing", endpoints: [], tunnel: "", vpnState: "UNSELECTED", allowLocalNetwork: true, service: false, automatic: false, ambiguous: false, candidates: [], others: [], monitorError: "", pfEnabled: false, anchorLoaded: false)
    }
}

public enum IpcCodec {
    public static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        guard let text = String(data: data, encoding: .utf8) else { throw PolicyError.needEndpoint }
        return text
    }

    public static func decode<T: Decodable>(_ type: T.Type, from line: String) throws -> T {
        guard let data = line.data(using: .utf8) else { throw PolicyError.needEndpoint }
        return try JSONDecoder().decode(type, from: data)
    }
}
