// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "DevMenubar",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "WorkApp", targets: ["WorkApp"])],
    targets: [
        .target(name: "WorkCore"),
        .target(name: "WorkSystem", dependencies: ["WorkCore"]),
        .executableTarget(name: "WorkApp", dependencies: ["WorkCore", "WorkSystem"]),
        .testTarget(name: "WorkCoreTests", dependencies: ["WorkCore"]),
        .testTarget(name: "WorkSystemTests", dependencies: ["WorkSystem", "WorkCore"]),
        .testTarget(name: "WorkAppTests", dependencies: ["WorkApp", "WorkCore", "WorkSystem"]),
    ],
    swiftLanguageModes: [.v5]
)
