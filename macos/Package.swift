// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KillSwitchMac",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "RuleDump", targets: ["RuleDump"]),
        .executable(name: "KillSwitchMac", targets: ["KillSwitchMac"]),
        .executable(name: "KillSwitchHelper", targets: ["KillSwitchHelper"]),
    ],
    targets: [
        .target(name: "GuardCore"),
        .executableTarget(name: "RuleDump", dependencies: ["GuardCore"]),
        .executableTarget(
            name: "KillSwitchHelper",
            dependencies: ["GuardCore"]
        ),
        .executableTarget(
            name: "KillSwitchMac",
            dependencies: ["GuardCore"],
            resources: [
                .copy("logo.png"),
                .copy("mascot"),
                .copy("locales"),
                .copy("install.sh"),
            ]
        ),
        .testTarget(name: "GuardCoreTests", dependencies: ["GuardCore"]),
    ]
)
