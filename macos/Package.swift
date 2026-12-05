// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KillSwitchMac",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "KillSwitchMac", targets: ["KillSwitchMac"])],
    targets: [
        .target(name: "GuardCore"),
        .executableTarget(name: "KillSwitchMac", dependencies: ["GuardCore"], resources: [.copy("logo.png")]),
        .testTarget(name: "GuardCoreTests", dependencies: ["GuardCore"])
    ]
)
