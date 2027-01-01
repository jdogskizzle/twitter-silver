// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SilverCore",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "SilverCore", targets: ["SilverCore"]),
        .library(name: "SilverFixtures", targets: ["SilverFixtures"]),
    ],
    targets: [
        .target(name: "SilverCore"),
        .target(name: "SilverFixtures"),
        .testTarget(name: "SilverCoreTests", dependencies: ["SilverCore", "SilverFixtures"]),
    ]
)
