import Foundation
import GuardCore

enum Backend {
    static func run(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else { throw Failure.message(text) }
        return text
    }

    static func interfaces() throws -> [String] {
        try run("/sbin/ifconfig", ["-l"]).split(whereSeparator: \.isWhitespace)
            .map(String.init).filter { $0.range(of: #"^utun[0-9]{1,5}$"#, options: .regularExpression) != nil }.sorted()
    }

    static func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func privileged(_ command: String) throws -> String {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return try run("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
    }

    static func enable(_ policy: Policy) throws -> String {
        // Check the currently loaded parent anchor, not merely a file on disk.
        let parent = try privileged("/sbin/pfctl -sr")
        guard Policy.hasParentAnchor(parent) else { throw Failure.message("The active PF rules do not include com.apple/*. No changes were made.") }
        let info = try privileged("/sbin/pfctl -s info")
        guard info.contains("Status: Enabled") else { throw Failure.message("PF is not enabled. No rules were changed. This preview does not enable PF globally.") }
        let data = Data(policy.rules.utf8).base64EncodedString()
        let pipe = "/usr/bin/printf %s \(quote(data)) | /usr/bin/base64 -D"
        // Validate with Apple's own parser before loading any rules.
        _ = try privileged("\(pipe) | /sbin/pfctl -n -a \(Policy.anchor) -f -")
        _ = try privileged("\(pipe) | /sbin/pfctl -a \(Policy.anchor) -f -")
        // Do not enable/disable PF globally: require it to be enabled already.
        return try inspect()
    }

    static func inspect() throws -> String {
        try privileged("/sbin/pfctl -s info; /sbin/pfctl -a \(Policy.anchor) -sr")
    }

    static func disable() throws {
        _ = try privileged("/sbin/pfctl -a \(Policy.anchor) -F rules")
    }
}

enum Failure: Error, LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(text) = self { return text }; return nil }
}
