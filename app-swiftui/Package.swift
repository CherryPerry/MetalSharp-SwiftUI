// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MetalSharp",
    platforms: [
        .macOS(.v27)
    ],
    products: [
        .executable(name: "MetalSharp", targets: ["MetalSharp"])
    ],
    targets: [
        .target(
            name: "MetalSharpKit",
            path: "Sources/MetalSharpKit",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "MetalSharp",
            dependencies: ["MetalSharpKit"],
            path: "Sources/MetalSharp"
        ),
        .testTarget(
            name: "MetalSharpTests",
            dependencies: ["MetalSharpKit"],
            path: "Tests/MetalSharpTests"
        ),
    ]
)
