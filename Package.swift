// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Holo",
    platforms: [
        // RealityKit can only move a character's face from iOS 18.
        .iOS(.v18),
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
        // An exact version, because each WebRTC release can change behaviour in
        // a call. Upgrade on purpose, and try it on the phone.
        .package(url: "https://github.com/stasel/WebRTC.git", exact: "159.0.0"),
    ],
    targets: [
        .target(
            name: "Holo",
            dependencies: [
                "HoloCore",
                .product(name: "WebRTC", package: "WebRTC"),
            ],
            resources: [
                // The whole folder, because the character in it isn't in Git:
                // naming a file that isn't there would stop the build.
                .copy("Character"),
            ]
        ),
    ]
)
