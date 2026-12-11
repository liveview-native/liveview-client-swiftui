// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "FyreStarter",
    platforms: [.iOS(.v18), .macOS(.v15), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "FyreStarter",
            dependencies: [
                .product(name: "FyreBridge", package: "liveview-client-swiftui"),
                .product(name: "FyreSwiftUI", package: "liveview-client-swiftui"),
            ],
            path: "Sources"
        ),
    ]
)
