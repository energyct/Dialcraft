// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BandKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "BandKit",
            targets: ["BandKit"]
        ),
    ],
    targets: [
        .target(
            name: "BandKit",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "BandKitTests",
            dependencies: ["BandKit"]
        ),
    ]
)
