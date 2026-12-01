// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BloomscrollCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BloomscrollCore", targets: ["BloomscrollCore"])],
    targets: [
        .target(name: "BloomscrollCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "BloomscrollCoreTests", dependencies: ["BloomscrollCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
