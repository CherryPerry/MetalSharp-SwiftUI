// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MetalSharp",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(name: "MetalSharp", targets: ["MetalSharp"])
    ],
    targets: [
        .executableTarget(name: "MetalSharp"),
        .testTarget(name: "MetalSharpTests", dependencies: ["MetalSharp"]),
    ]
)
