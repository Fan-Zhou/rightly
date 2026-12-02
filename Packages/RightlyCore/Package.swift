// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "RightlyCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.library(name: "RightlyCore", targets: ["RightlyCore"])],
    targets: [
        .target(name: "RightlyCore"),
        .testTarget(name: "RightlyCoreTests", dependencies: ["RightlyCore"]),
    ]
)
