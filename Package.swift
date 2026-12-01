// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HueParty",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HuePartyCore"),
        .executableTarget(name: "HueParty", dependencies: ["HuePartyCore"]),
        .testTarget(name: "HuePartyCoreTests", dependencies: ["HuePartyCore"]),
    ]
)
