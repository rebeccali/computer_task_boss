// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TaskBoss",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TaskBossCore",
            targets: ["TaskBossCore"]
        ),
        .executable(
            name: "TaskBoss",
            targets: ["TaskBossApp"]
        )
    ],
    targets: [
        .target(
            name: "TaskBossCore",
            path: "Sources/TaskBossCore"
        ),
        .executableTarget(
            name: "TaskBossApp",
            dependencies: ["TaskBossCore"],
            path: "Sources/TaskBossApp"
        ),
        .testTarget(
            name: "TaskBossCoreTests",
            dependencies: ["TaskBossCore"],
            path: "Tests/TaskBossCoreTests"
        )
    ]
)
