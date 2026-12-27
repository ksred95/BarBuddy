// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BarBuddy",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "BarBuddyCore"),
        .executableTarget(name: "BarBuddy", dependencies: ["BarBuddyCore"]),
        .testTarget(name: "BarBuddyCoreTests", dependencies: ["BarBuddyCore"]),
    ],
    swiftLanguageModes: [.v5]
)
