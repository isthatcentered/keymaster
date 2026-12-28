// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Keymaster",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Keymaster", path: "Sources/App"),
        .executableTarget(name: "keymaster-helper", path: "Sources/Helper"),
    ]
)
