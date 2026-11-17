// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CwitchKit",
    platforms: [.macOS(.v14)],
    products: [
        // The messages and transport shared by the Cwitch app and its `cwitch` command-line tool.
        .library(name: "CwitchIPC", targets: ["CwitchIPC"]),
    ],
    targets: [
        .target(name: "CwitchIPC"),
    ]
)
