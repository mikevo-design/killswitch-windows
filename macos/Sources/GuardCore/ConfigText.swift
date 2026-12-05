import Foundation

public struct GuardConfig: Equatable {
    public var enabled: Bool
    public var endpoints: [String]
    public var allowLocalNetwork: Bool
    public var pinnedName: String
    public var pinnedIndex: Int?
    public var followDefaultRoute: Bool
    public var ownerUid: Int

    public init(enabled: Bool, endpoints: [String], allowLocalNetwork: Bool, pinnedName: String, pinnedIndex: Int?, followDefaultRoute: Bool, ownerUid: Int) {
        self.enabled = enabled
        self.endpoints = endpoints
        self.allowLocalNetwork = allowLocalNetwork
        self.pinnedName = pinnedName
        self.pinnedIndex = pinnedIndex
        self.followDefaultRoute = followDefaultRoute
        self.ownerUid = ownerUid
    }

    public static let empty = GuardConfig(enabled: false, endpoints: [], allowLocalNetwork: true, pinnedName: "", pinnedIndex: nil, followDefaultRoute: true, ownerUid: 0)

    public var pin: TunnelPin {
        TunnelPin(name: pinnedName.isEmpty ? nil : pinnedName, index: pinnedIndex, followDefaultRoute: followDefaultRoute)
    }
}

public enum ConfigText {
    public static func encode(_ config: GuardConfig) -> [String: String] {
        let endpoints = config.endpoints.filter(Policy.isEndpoint)
        return [
            "enabled": config.enabled ? "true" : "false",
            "endpoints": endpoints.isEmpty ? "" : endpoints.joined(separator: "\n") + "\n",
            "allow-local": config.allowLocalNetwork ? "true" : "false",
            "pinned-name": Policy.isTunnelName(config.pinnedName) ? config.pinnedName : "",
            "pinned-index": config.pinnedIndex.map(String.init) ?? "",
            "follow-default": config.followDefaultRoute ? "true" : "false",
            "owner-uid": String(max(0, config.ownerUid)),
        ]
    }

    public static func decode(_ files: [String: String]) -> GuardConfig {
        var config = GuardConfig.empty
        config.enabled = files["enabled"]?.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
        config.allowLocalNetwork = files["allow-local"]?.trimmingCharacters(in: .whitespacesAndNewlines) != "false"
        config.followDefaultRoute = files["follow-default"]?.trimmingCharacters(in: .whitespacesAndNewlines) != "false"
        let name = files["pinned-name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        config.pinnedName = Policy.isTunnelName(name) ? name : ""
        if let indexText = files["pinned-index"]?.trimmingCharacters(in: .whitespacesAndNewlines), let index = Int(indexText), index >= 0 {
            config.pinnedIndex = index
        }
        if let owner = files["owner-uid"]?.trimmingCharacters(in: .whitespacesAndNewlines), let uid = Int(owner), uid >= 0 {
            config.ownerUid = uid
        }
        var endpoints: [String] = []
        for line in (files["endpoints"] ?? "").split(whereSeparator: \.isNewline) {
            let token = line.trimmingCharacters(in: .whitespaces)
            if Policy.isEndpoint(token), !endpoints.contains(token) { endpoints.append(token) }
        }
        config.endpoints = endpoints
        return config
    }
}
