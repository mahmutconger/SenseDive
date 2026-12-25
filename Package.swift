// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Duyum",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Duyum", targets: ["Duyum"]),
        .library(name: "DuyumCore", targets: ["DuyumCore"])
    ],
    targets: [
        .target(name: "DuyumCore"),
        .executableTarget(name: "Duyum", dependencies: ["DuyumCore"]),
        .testTarget(name: "DuyumCoreTests", dependencies: ["DuyumCore"])
    ]
)
