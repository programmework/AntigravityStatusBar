// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AntigravityStatusBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AntigravityStatusBarCore",
            targets: ["AntigravityStatusBarCore"]
        ),
        .executable(
            name: "AntigravityStatusBar",
            targets: ["AntigravityStatusBar"]
        )
    ],
    targets: [
        .target(
            name: "AntigravityStatusBarCore",
            path: "Sources/AntigravityStatusBarCore"
        ),
        .executableTarget(
            name: "AntigravityStatusBar",
            dependencies: ["AntigravityStatusBarCore"],
            path: "Sources/AntigravityStatusBar"
        ),
        .testTarget(
            name: "AntigravityStatusBarCoreTests",
            dependencies: ["AntigravityStatusBarCore"],
            path: "Tests/AntigravityStatusBarCoreTests"
        )
    ]
)
