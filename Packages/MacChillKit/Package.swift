// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacChillKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MacChillMonitorCore", targets: ["MacChillMonitorCore"]),
        .library(name: "MacChillMonitorSystem", targets: ["MacChillMonitorSystem"]),
    ],
    targets: [
        .target(
            name: "MacChillMonitorCore",
            resources: [.process("Resources")]
        ),
        .target(name: "MacChillMonitorSystem", dependencies: ["MacChillMonitorCore"]),
        .testTarget(name: "MacChillMonitorCoreTests", dependencies: ["MacChillMonitorCore"]),
        .testTarget(name: "MacChillMonitorSystemTests", dependencies: ["MacChillMonitorSystem"]),
    ]
)
