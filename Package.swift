// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SenseDive",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "SenseDive", targets: ["SenseDive"]),
        .library(name: "SenseDiveCore", targets: ["SenseDiveCore"])
    ],
    targets: [
        .target(name: "SenseDiveCore"),
        .executableTarget(name: "SenseDive", dependencies: ["SenseDiveCore"]),
        .testTarget(name: "SenseDiveCoreTests", dependencies: ["SenseDiveCore"])
    ]
)
