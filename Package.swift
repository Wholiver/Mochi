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
        ),
        .executable(
            name: "mac-control-mcp",
            targets: ["MacControlMCP"]
        ),
        .library(
            name: "MacControlKit",
            targets: ["MacControlKit"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "MacControlKit",
            path: "Sources/MacControlKit"
        ),
        .executableTarget(
            name: "MacControlMCP",
            dependencies: ["MacControlKit"],
            path: "Sources/MacControlMCP"
        ),
        .executableTarget(
            name: "NotchAgent",
            dependencies: ["MacControlKit"],
            path: "Sources/NotchAgent",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "NotchAgentTests",
            dependencies: ["NotchAgent", "MacControlKit"],
            path: "Tests/NotchAgentTests"
        )
    ]
)
