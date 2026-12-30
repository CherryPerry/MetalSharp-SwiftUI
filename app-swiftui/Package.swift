// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MetalSharp",
    platforms: [
        .macOS("27.0")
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
