// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BoopCore",
    platforms: [
        .iOS("26.0"),
        .watchOS("26.0"),
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "BoopCore",
            targets: ["BoopCore"]
        )
    ],
    targets: [
        .target(
            name: "BoopCore",
            resources: [
                .process("Artwork.xcassets"),
                .copy("VoicePacks")
            ]
        ),
        .testTarget(
            name: "BoopCoreTests",
            dependencies: ["BoopCore"]
        )
    ]
)
