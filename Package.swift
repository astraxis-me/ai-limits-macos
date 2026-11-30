// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AILimits",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AILimitsCore",
            targets: ["AILimitsCore"]
        ),
        .executable(
            name: "AILimits",
            targets: ["AILimits"]
        )
    ],
    targets: [
        .target(
            name: "AILimitsCore",
            path: "Sources/AILimitsCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "AILimits",
            dependencies: ["AILimitsCore"],
            path: "Sources/AILimits",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "AILimitsTests",
            dependencies: ["AILimitsCore"],
            path: "Tests/AILimitsTests"
        )
    ]
)
