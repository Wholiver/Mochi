// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchAgent",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "NotchAgent",
            targets: ["NotchAgent"]
        )
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "NotchAgent",
            path: "Sources/NotchAgent",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "NotchAgentTests",
            dependencies: ["NotchAgent"],
            path: "Tests/NotchAgentTests"
        )
    ]
)
