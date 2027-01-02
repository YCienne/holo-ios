// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HoloCore",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "HoloCore",
            targets: ["HoloCore"]
        ),
    ],
    targets: [
        .target(
            name: "HoloCore"
        ),
        .testTarget(
            name: "HoloCoreTests",
            dependencies: ["HoloCore"]
        ),
    ]
)
