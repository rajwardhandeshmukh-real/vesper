// swift-tools-version:6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Bloom",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "BloomApp", targets: ["BloomApp"]),
        .library(name: "BloomSaver", type: .dynamic, targets: ["BloomSaver"]),
    ],
    targets: [
        .target(name: "BloomCore", swiftSettings: v5),
        .executableTarget(name: "BloomApp", dependencies: ["BloomCore"], swiftSettings: v5),
        .target(name: "BloomSaver", dependencies: ["BloomCore"], swiftSettings: v5),
        .executableTarget(name: "BloomPreview", dependencies: ["BloomCore"], swiftSettings: v5),
        .testTarget(name: "BloomCoreTests", dependencies: ["BloomCore"], swiftSettings: v5),
    ]
)
