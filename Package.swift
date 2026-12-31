// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Holo",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // xtool builds the app from the package's one library product, and the
        // product's name becomes the app's name on the home screen.
        .library(
            name: "Holo",
            targets: ["Holo"]
        ),
    ],
    dependencies: [
        .package(path: "HoloCore"),
    ],
    targets: [
        .target(
            name: "Holo",
            dependencies: ["HoloCore"]
        ),
    ]
)
