// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Mochi",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Mochi",
            targets: ["Mochi"]
        )
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "Mochi",
            path: "Sources/Mochi",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "MochiTests",
            dependencies: ["Mochi"],
            path: "Tests/MochiTests"
        )
    ]
)
