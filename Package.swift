// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "macchill",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "macchilld", targets: ["macchilld"]),
        .executable(name: "macchill", targets: ["macchill"]),
        .executable(name: "MacChillApp", targets: ["MacChillApp"]),
    ],
    dependencies: [
        .package(path: "Packages/MacChillKit")
    ],
    targets: [
        .target(
            name: "MacChillCore",
            path: "Sources/MacChillCore"
        ),
        .executableTarget(
            name: "macchilld",
            dependencies: [
                "MacChillCore",
                .product(name: "MacChillMonitorCore", package: "MacChillKit"),
                .product(name: "MacChillMonitorSystem", package: "MacChillKit"),
            ],
            path: "Sources/macchilld",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Network"),
            ]
        ),
        .executableTarget(
            name: "macchill",
            dependencies: ["MacChillCore"],
            path: "Sources/macchill"
        ),
        .executableTarget(
            name: "MacChillApp",
            dependencies: [
                "MacChillCore",
                .product(name: "MacChillMonitorCore", package: "MacChillKit"),
                .product(name: "MacChillMonitorSystem", package: "MacChillKit"),
            ],
            path: "Sources/MacChillApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Charts"),
                .linkedFramework("UserNotifications"),
            ]
        ),
    ]
)
