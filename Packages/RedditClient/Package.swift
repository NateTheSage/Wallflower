// swift-tools-version:6.0

import PackageDescription

let package = Package(
    name: "RedditClient",
    platforms: [
        .macOS(.v12), .iOS(.v15)
    ],
    products: [
        .library(name: "RedditClient", targets: ["RedditClient"]),
        .library(name: "RedditLibrary", targets: ["RedditLibrary"]),
        .executable(name: "reddit-probe", targets: ["RedditProbe"]),
    ],
    targets: [
        .target(name: "RedditClient"),
        .target(name: "RedditLibrary", dependencies: ["RedditClient"]),
        .executableTarget(name: "RedditProbe", dependencies: ["RedditClient"]),
        .testTarget(name: "RedditClientTests", dependencies: ["RedditClient"]),
        .testTarget(name: "RedditLibraryTests", dependencies: ["RedditLibrary"]),
    ]
)
