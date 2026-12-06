import Foundation
import GuardCore

let tunnelArgument = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "utun4"
let tunnel = tunnelArgument == "none" ? nil : tunnelArgument
let endpoints = CommandLine.arguments.count > 2
    ? CommandLine.arguments[2].split(separator: ",").map(String.init)
    : ["203.0.113.42"]
let allowLocal = CommandLine.arguments.count < 4 || CommandLine.arguments[3] != "nolocal"
do {
    let policy = try Policy(tunnel: tunnel, endpoints: endpoints, allowLocalNetwork: allowLocal)
    print(policy.rules, terminator: "")
} catch {
    fputs("RuleDump: \(error)\n", stderr)
    exit(1)
}
