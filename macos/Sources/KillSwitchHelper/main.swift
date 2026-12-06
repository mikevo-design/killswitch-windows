import Darwin
import Foundation
import GuardCore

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

private func bindSocket(_ path: String) throws -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    var one: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one)))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    _ = unlink(path)
    guard var address = unixAddress(path) else {
        close(fd)
        throw POSIXError(.ENAMETOOLONG)
    }
    let bound = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
            bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard bound == 0 else {
        let code = errno
        close(fd)
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
    guard listen(fd, 16) == 0 else {
        let code = errno
        close(fd)
        throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
    return fd
}

private func setTimeout(_ fd: Int32) {
    var timeout = timeval(tv_sec: 20, tv_usec: 0)
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var one: Int32 = 1
    _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout.size(ofValue: one)))
}

private func readLine(_ fd: Int32) -> String? {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(256)
    while bytes.count < 65536 {
        var byte: UInt8 = 0
        let count = read(fd, &byte, 1)
        if count == 0 { break }
        if count < 0 {
            if errno == EINTR { continue }
            return nil
        }
        if byte == 10 { break }
        if byte != 13 { bytes.append(byte) }
    }
    guard !bytes.isEmpty else { return nil }
    return String(bytes: bytes, encoding: .utf8)
}

private func writeAll(_ fd: Int32, _ text: String) {
    var data = Array(text.utf8)
    data.append(10)
    var sent = 0
    while sent < data.count {
        let count = data.withUnsafeBytes { buffer -> Int in
            guard let base = buffer.baseAddress else { return -1 }
            return write(fd, base.advanced(by: sent), data.count - sent)
        }
        if count < 0 {
            if errno == EINTR { continue }
            return
        }
        sent += count
    }
}

private func writeResponse(_ fd: Int32, _ response: IpcResponse) {
    guard let line = try? IpcCodec.encode(response) else { return }
    writeAll(fd, line)
}

private func serve() throws {
    let fd = try bindSocket(SupportPath.socket)
    let owner = loadConfig().ownerUid
    if owner > 0 {
        _ = chown(SupportPath.socket, uid_t(owner), 0)
        _ = chmod(SupportPath.socket, 0o600)
    } else {
        _ = chmod(SupportPath.socket, 0o600)
    }
    while true {
        let client = accept(fd, nil, nil)
        if client < 0 {
            if errno == EINTR { continue }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        setTimeout(client)
        DispatchQueue.global(qos: .userInitiated).async {
            defer { close(client) }
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0 else { return }
            let allowed = loadConfig().ownerUid
            if uid != 0 && (allowed == 0 || Int(uid) != allowed) {
                var denied = Controller.shared.current()
                denied.ok = false
                denied.error = "KS:admin"
                denied.service = true
                writeResponse(client, denied)
                return
            }
            guard let line = readLine(client), let request = try? IpcCodec.decode(IpcRequest.self, from: line) else { return }
            let response = request.cmd == "status"
                ? Controller.shared.current()
                : Controller.shared.perform { Controller.shared.handle(request) }
            writeResponse(client, response)
        }
    }
}

signal(SIGPIPE, SIG_IGN)
if CommandLine.arguments.contains("--version") {
    fputs("KillSwitchHelper\n", stdout)
    exit(0)
}
if geteuid() != 0 {
    fputs("Kill Switch helper must run as root.\n", stderr)
    exit(1)
}
Controller.shared.start()
do {
    try serve()
} catch {
    helperLog("socket failed: \(error)")
    exit(1)
}
