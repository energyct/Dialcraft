// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BandKit",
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
            name: "BandKit"
        ),
        .testTarget(
            name: "BandKitTests",
            dependencies: ["BandKit"]
        ),
    ]
)
