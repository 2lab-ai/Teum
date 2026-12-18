// swift-tools-version: 5.10

import PackageDescription

// One Rust library for all hosts. The Linux test target links Cargo's libteum.a directly.
#if os(Linux)
let native = Target.systemLibrary(name: "TeumNative")
#else
let native = Target.binaryTarget(name: "TeumNative", path: "TeumNative.xcframework")
#endif

let package = Package(
    name: "TeumCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "TeumCore", targets: ["TeumCore"]),
    ],
    targets: [
        native,
        .target(name: "TeumCore", dependencies: ["TeumNative"]),
        .testTarget(name: "TeumCoreTests", dependencies: ["TeumCore"]),
    ]
)
