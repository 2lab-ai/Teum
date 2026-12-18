// swift-tools-version: 5.10

import PackageDescription

// TeumApple — everything Apple-specific the app, widget and packages share: the App Group stores
// (notes, D-Days, settings, Talk Alarms), keychain, audio, transcription, media, notifications and
// today's GitHub sync (.prd/02-architecture.md §3). TeumCore stays portable; this package does not.
// The former Infrastructure package was folded in here in R4 W4.12.
let package = Package(
    name: "TeumApple",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "TeumApple", targets: ["TeumApple"]),
        .library(name: "TeumWidgetSupport", targets: ["TeumWidgetSupport"]),
    ],
    dependencies: [
        .package(name: "TeumCore", path: "../TeumCore"),
    ],
    targets: [
        .target(name: "TeumWidgetSupport", dependencies: [.product(name: "TeumCore", package: "TeumCore")]),
        .target(name: "TeumApple", dependencies: ["TeumWidgetSupport", .product(name: "TeumCore", package: "TeumCore")]),
        .testTarget(name: "TeumAppleTests", dependencies: ["TeumApple"]),
    ]
)
