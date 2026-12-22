// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "xcode-tools",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "xcode-tools", targets: ["xcode-tools"]),
        .library(name: "XcodeToolsCore", targets: ["XcodeToolsCore"])
    ],
    targets: [
        .target(name: "XcodeToolsCore"),
        .executableTarget(name: "xcode-tools", dependencies: ["XcodeToolsCore"]),
        .testTarget(name: "XcodeToolsCoreTests", dependencies: ["XcodeToolsCore"]),
        .testTarget(name: "CommandTests", dependencies: ["xcode-tools"])
    ]
)
