// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Sentinel",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SentinelCore", targets: ["SentinelCore"]),
        .executable(name: "Sentinel", targets: ["Sentinel"]),
    ],
    targets: [
        .target(
            name: "CSMC",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(name: "SentinelCore", dependencies: ["CSMC"]),
        .executableTarget(
            name: "Sentinel",
            dependencies: ["SentinelCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "SentinelCoreTests", dependencies: ["SentinelCore"]),
    ]
)
