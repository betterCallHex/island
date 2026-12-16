// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Island",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "island", targets: ["Island"])],
    targets: [
        .target(name: "IslandKit"),
        .executableTarget(name: "Island", dependencies: ["IslandKit"]),
        .testTarget(name: "IslandTests", dependencies: ["IslandKit"]),
    ]
)
