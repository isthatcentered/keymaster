// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Kover",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Kover", path: "Sources/KoverApp"),
        .executableTarget(name: "kover-helper", path: "Sources/KoverHelper"),
    ]
)
