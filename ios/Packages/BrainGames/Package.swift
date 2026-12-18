// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "BrainGames",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "BrainGames",
            targets: ["BrainGames"]
        ),
    ],
    dependencies: [
        .package(path: "../TeumCore"),
    ],
    targets: [
        .target(
            name: "BrainGames",
            dependencies: [.product(name: "TeumCore", package: "TeumCore")]
        ),
        .testTarget(
            name: "BrainGamesTests",
            dependencies: ["BrainGames"]
        ),
    ]
)
