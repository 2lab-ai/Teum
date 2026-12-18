// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FluidIsland",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "FluidIsland", targets: ["FluidIsland"]),
    ],
    targets: [
        .target(
            name: "FluidIsland",
            dependencies: [],
            path: "Sources/FluidIsland"
        ),
    ]
)
