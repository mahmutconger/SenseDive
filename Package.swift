// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SenseDive",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "SenseDive", targets: ["SenseDive"]),
        .library(name: "SenseDiveCore", targets: ["SenseDiveCore"]),
        .library(name: "TurkishSpeechText", targets: ["TurkishSpeechText"])
    ],
    targets: [
        .target(name: "SenseDiveCore", dependencies: ["TurkishSpeechText"]),
        .target(name: "TurkishSpeechText"),
        .executableTarget(name: "SenseDive", dependencies: ["SenseDiveCore", "TurkishSpeechText"]),
        .testTarget(name: "SenseDiveCoreTests", dependencies: ["SenseDiveCore"]),
        .testTarget(name: "TurkishSpeechTextTests", dependencies: ["TurkishSpeechText"], resources: [.copy("sentences.json")])
    ]
)
