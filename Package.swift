// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "UsageBall",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "UsageBall", targets: ["UsageBall"])
    ],
    targets: [
        .executableTarget(
            name: "UsageBall",
            path: "Sources/UsageBall"
        ),
        .testTarget(
            name: "UsageBallTests",
            dependencies: ["UsageBall"],
            path: "Tests/UsageBallTests"
        )
    ]
)
