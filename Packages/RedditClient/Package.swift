// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "RedditClient",
    platforms: [
        .macOS(.v12), .iOS(.v15)
    ],
    products: [
        .library(name: "RedditClient", targets: ["RedditClient"]),
        .executable(name: "reddit-probe", targets: ["RedditProbe"]),
    ],
    targets: [
        .target(name: "RedditClient"),
        .executableTarget(name: "RedditProbe", dependencies: ["RedditClient"]),
        .testTarget(name: "RedditClientTests", dependencies: ["RedditClient"]),
    ]
)
