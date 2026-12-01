// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BreezeCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "BreezeCore", targets: ["BreezeCore"]),
    ],
    targets: [
        .target(
            name: "BreezeCore",
            path: ".",
            exclude: ["Tests"],
            sources: ["Crypto", "Protocol", "Network"]
        ),
        .testTarget(
            name: "BreezeCoreTests",
            dependencies: ["BreezeCore"],
            path: "Tests/BreezeCoreTests"
        ),
    ]
)
