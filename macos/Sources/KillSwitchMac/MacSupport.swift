import AppKit
import Darwin
import Foundation
import GuardCore

enum Palette {
    static let bg = NSColor(srgbRed: 9.0 / 255, green: 12.0 / 255, blue: 9.0 / 255, alpha: 1)
    static let text = NSColor(srgbRed: 245.0 / 255, green: 245.0 / 255, blue: 245.0 / 255, alpha: 1)
    static let muted = NSColor(srgbRed: 157.0 / 255, green: 172.0 / 255, blue: 151.0 / 255, alpha: 1)
    static let lime = NSColor(srgbRed: 181.0 / 255, green: 1, blue: 0, alpha: 1)
    static let field = NSColor(srgbRed: 19.0 / 255, green: 25.0 / 255, blue: 17.0 / 255, alpha: 1)
    static let line = NSColor(srgbRed: 49.0 / 255, green: 65.0 / 255, blue: 39.0 / 255, alpha: 1)
    static let error = NSColor(srgbRed: 225.0 / 255, green: 98.0 / 255, blue: 104.0 / 255, alpha: 1)
    static let ink = NSColor(srgbRed: 13.0 / 255, green: 20.0 / 255, blue: 4.0 / 255, alpha: 1)
}

final class Catalog {
    static let shared = Catalog()
    private(set) var preference = "auto"
    private(set) var language = "en"
    private var table: [String: String] = [:]
    private var english: [String: String] = [:]

    private init() {
        english = Self.load("en") ?? [:]
        table = english
        let saved = UserDefaults.standard.string(forKey: "language") ?? "auto"
        select(saved, save: false)
    }

    func select(_ preference: String, save: Bool) {
        let supported = ["en", "ru", "es", "zh"]
        let choice = supported.contains(preference) || preference == "auto" ? preference : "auto"
        self.preference = choice
        language = Locales.resolve(preference: choice, preferredLanguages: Locale.preferredLanguages, supported: supported)
        table = language == "en" ? english : (Self.load(language) ?? english)
        if save { UserDefaults.standard.set(choice, forKey: "language") }
    }

    func t(_ key: String, _ args: String...) -> String {
        Locales.format(table[key] ?? english[key] ?? key, args)
    }

    func present(_ error: String) -> String {
        if error.isEmpty { return "" }
        guard error.hasPrefix("KS:") else { return t("systemError") + "\n" + error }
        let parts = error.dropFirst(3).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let key = parts.first ?? error
        let arg = parts.count > 1 ? parts[1] : ""
        return arg.isEmpty ? t(key) : t(key, arg)
    }

    private static func load(_ code: String) -> [String: String]? {
        guard let url = bundledResource(code, "xml", subdirectory: "locales") ?? bundledResource(code, "xml") else { return nil }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let parsed = Locales.parse(text)
        return parsed.isEmpty ? nil : parsed
    }
}

/// SwiftPM's generated `Bundle.module` fatalErrors when this executable is
/// assembled into an .app by hand. The resource bundle is copied to
/// Contents/Resources, which that accessor does not reliably search.
/// Missing files return nil so launch can continue.
func bundledResource(_ name: String, _ ext: String, subdirectory: String? = nil) -> URL? {
    let fileName = "\(name).\(ext)"
    for root in resourceRoots() {
        let bases = subdirectory.map { [root.appendingPathComponent($0), root] } ?? [root]
        for base in bases {
            let url = base.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
    }
    return nil
}

private func resourceRoots() -> [URL] {
    let bundleName = "KillSwitchMac_KillSwitchMac.bundle"
    let executableDir = Bundle.main.executableURL?.deletingLastPathComponent()
        ?? URL(fileURLWithPath: CommandLine.arguments.first ?? ".").deletingLastPathComponent()
    let contentsDir = executableDir.deletingLastPathComponent()
    let candidates = [
        Bundle.main.resourceURL?.appendingPathComponent(bundleName),
        contentsDir.appendingPathComponent("Resources").appendingPathComponent(bundleName),
        Bundle.main.bundleURL.appendingPathComponent("Contents/Resources").appendingPathComponent(bundleName),
        executableDir.appendingPathComponent(bundleName),
        Bundle.main.resourceURL,
        contentsDir.appendingPathComponent("Resources"),
        executableDir,
    ]
    var seen = Set<String>()
    var roots: [URL] = []
    for case let url? in candidates {
        let path = url.path
        if seen.insert(path).inserted, FileManager.default.fileExists(atPath: path) {
            roots.append(url)
        }
    }
    return roots
}

func helperBinary() -> URL? {
    if let url = Bundle.main.url(forAuxiliaryExecutable: "KillSwitchHelper"), FileManager.default.isExecutableFile(atPath: url.path) {
        return url
    }
    let beside = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("KillSwitchHelper")
    return FileManager.default.isExecutableFile(atPath: beside.path) ? beside : nil
}

enum HelperClient {
    static func call(_ request: IpcRequest) -> IpcResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .serviceMissing() }
        defer { close(fd) }
        var timeout = timeval(tv_sec: request.cmd == "status" ? 8 : 30, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one)))
        guard var address = unixAddress(SupportSocket) else { return .serviceMissing() }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return .serviceMissing() }
        guard let line = try? IpcCodec.encode(request) else { return .serviceMissing() }
        var data = Array(line.utf8)
        data.append(10)
        var sent = 0
        while sent < data.count {
            let count = data.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return write(fd, base.advanced(by: sent), data.count - sent)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return failed("KS:timeout")
            }
            sent += count
        }
        var collected: [UInt8] = []
        while collected.count < 65536 {
            var byte: UInt8 = 0
            let count = read(fd, &byte, 1)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return failed("KS:timeout")
            }
            if byte == 10 { break }
            collected.append(byte)
        }
        guard let text = String(bytes: collected, encoding: .utf8), let response = try? IpcCodec.decode(IpcResponse.self, from: text) else {
            return failed("KS:timeout")
        }
        return response
    }

    static func waitUntilAvailable() -> IpcResponse {
        var latest = IpcResponse.serviceMissing()
        for _ in 0..<20 {
            latest = call(IpcRequest(cmd: "status"))
            if latest.service && latest.error != "KS:serviceMissing" { return latest }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return latest
    }

    private static func failed(_ code: String) -> IpcResponse {
        var response = IpcResponse.serviceMissing()
        response.error = code
        response.service = true
        return response
    }
}

private let SupportSocket = "/var/run/design.mikevo.killswitch.sock"

private func unixAddress(_ path: String) -> sockaddr_un? {
    var address = sockaddr_un()
    let bytes = Array(path.utf8)
    guard bytes.count + 1 < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address) { raw in
        _ = raw.initializeMemory(as: UInt8.self, repeating: 0)
    }
    address.sun_family = sa_family_t(AF_UNIX)
    let stored = withUnsafeMutableBytes(of: &address.sun_path) { raw -> Bool in
        let buffer = raw.bindMemory(to: UInt8.self)
        guard bytes.count < buffer.count else { return false }
        for (offset, byte) in bytes.enumerated() { buffer[offset] = byte }
        buffer[bytes.count] = 0
        return true
    }
    return stored ? address : nil
}

enum AdminShell {
    static func run(script: URL, arguments: [String], prompt: String) throws -> String {
        var source = "do shell script \"/bin/sh \" & quoted form of \(apple(script.path))"
        for argument in arguments {
            source += " & \" \" & quoted form of \(apple(argument))"
        }
        source += " with prompt \(apple(prompt)) with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if process.terminationStatus != 0 {
            let lowered = text.lowercased()
            if lowered.contains("cancel") || text.contains("-128") { throw AdminFailure.cancelled }
            throw AdminFailure.message(text.isEmpty ? "KS:installFailed" : text)
        }
        return text
    }

    private static func apple(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

enum AdminFailure: Error {
    case cancelled
    case message(String)
}

final class CommandButton: NSButton {
    enum Kind { case primary, danger, quiet }

    init(title: String) {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        font = .systemFont(ofSize: 15, weight: .semibold)
        focusRingType = .none
        setButtonType(.momentaryPushIn)
        style(.primary, title: title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func style(_ kind: Kind, title text: String) {
        let color: NSColor
        let background: NSColor
        switch kind {
        case .primary:
            color = Palette.ink
            background = Palette.lime
        case .danger:
            color = Palette.error
            background = Palette.bg
        case .quiet:
            color = Palette.text
            background = Palette.field
        }
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = background.cgColor
        layer?.borderWidth = kind == .danger ? 1 : 0
        layer?.borderColor = Palette.error.cgColor
        attributedTitle = NSAttributedString(string: text, attributes: [
            .foregroundColor: color,
            .font: font as Any,
        ])
    }
}

final class LampView: NSView {
    var color = NSColor.gray { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 16, height: 16) }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(rect: NSRect(x: 4, y: 4, width: 8, height: 8)).fill()
    }
}

final class SeparatorView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Palette.line.setStroke()
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: bounds.midY))
        path.line(to: NSPoint(x: bounds.width, y: bounds.midY))
        path.lineWidth = 1
        let dashes: [CGFloat] = [6, 6]
        path.setLineDash(dashes, count: 2, phase: 0)
        path.stroke()
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
