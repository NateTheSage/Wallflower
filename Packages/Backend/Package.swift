// swift-tools-version:5.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Backend",
    platforms: [
        .macOS("12"), .iOS("15")
    ],
    products: [
        .library(
            name: "Backend",
            targets: ["Backend"]),
    ],
    dependencies: [
        .package(url: "https://github.com/kishikawakatsumi/KeychainAccess", from: "4.2.0"),
        .package(path: "../RedditClient"),
    ],
    targets: [
        .target(
            name: "Backend",
            dependencies: ["KeychainAccess",
                           .product(name: "RedditClient", package: "RedditClient"),
                           .product(name: "RedditLibrary", package: "RedditClient")],
            resources: [.process("Resources")]),
        .testTarget(
            name: "BackendTests",
            dependencies: ["Backend"]),
    ]
)
