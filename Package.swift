// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchSnip",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "NotchSnip"),
        .testTarget(name: "NotchSnipTests", dependencies: ["NotchSnip"]),
    ]
)
