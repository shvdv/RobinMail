// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RobinMail",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "RobinMail",
            path: "Sources/RobinMail",
            exclude: ["RobinMail.entitlements"],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "RobinMailTests",
            dependencies: ["RobinMail"],
            path: "Tests/RobinMailTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
