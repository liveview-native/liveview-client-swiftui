// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "FyreSwiftUI",
    platforms: [.iOS(.v18), .macOS(.v15), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(
            name: "FyreBridge",
            targets: ["FyreBridge"]
        ),
        .library(
            name: "FyreSwiftUI",
            targets: ["FyreSwiftUI"]
        ),
        .library(
            name: "FyreShowcaseKit",
            targets: ["FyreShowcaseKit"]
        ),
        .executable(
            name: "FyrePreviewApp",
            targets: ["FyrePreviewApp"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax", from: "602.0.0"),
    ],
    targets: [
        .target(
            name: "FyreBridge",
            dependencies: []
        ),
        .target(
            name: "FyreSwiftUI",
            dependencies: [
                "FyreBridge",
                .product(name: "SwiftParser", package: "swift-syntax"),
            ]
        ),
        .target(
            name: "FyreShowcaseKit",
            dependencies: [
                "FyreBridge",
                "FyreSwiftUI",
            ]
        ),
        .executableTarget(
            name: "FyrePreviewApp",
            dependencies: [
                "FyreBridge",
                "FyreSwiftUI",
                "FyreShowcaseKit",
            ]
        ),
        .testTarget(
            name: "FyreBridgeTests",
            dependencies: ["FyreBridge"]
        ),
        .testTarget(
            name: "FyreSwiftUITests",
            dependencies: [
                "FyreBridge",
                "FyreSwiftUI",
                "FyreShowcaseKit",
                .product(name: "SwiftSyntax", package: "swift-syntax"),
            ]
        ),
    ]
)
