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
            name: "FyreLocation",
            targets: ["FyreLocation"]
        ),
        .library(
            name: "FyreMotion",
            targets: ["FyreMotion"]
        ),
        .library(
            name: "FyreNotifications",
            targets: ["FyreNotifications"]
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
    dependencies: [],
    targets: [
        .target(
            name: "FyreBridge",
            dependencies: [],
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
            ]
        ),
        .target(
            name: "FyreSwiftUI",
            dependencies: ["FyreBridge"],
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
            ]
        ),
        .target(
            name: "FyreLocation",
            dependencies: ["FyreBridge"]
        ),
        .target(
            name: "FyreMotion",
            dependencies: ["FyreBridge"]
        ),
        .target(
            name: "FyreNotifications",
            dependencies: ["FyreBridge"]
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
            ]
        ),
        .testTarget(
            name: "FyreCapabilitiesTests",
            dependencies: [
                "FyreBridge",
                "FyreSwiftUI",
                "FyreLocation",
                "FyreMotion",
                "FyreNotifications",
            ]
        ),
    ]
)
