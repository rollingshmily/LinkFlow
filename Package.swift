// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LinkFlow",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "LinkFlowCore", targets: ["LinkFlowCore"]),
        .executable(name: "LinkFlow", targets: ["LinkFlowApp"]),
        .executable(name: "LinkFlowSelfTest", targets: ["LinkFlowSelfTest"])
    ],
    targets: [
        .target(
            name: "LinkFlowCore",
            path: "Sources/LinkFlowCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "LinkFlowApp",
            dependencies: ["LinkFlowCore"],
            path: "Sources/LinkFlowApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "LinkFlowSelfTest",
            dependencies: ["LinkFlowCore"],
            path: "Sources/LinkFlowSelfTest",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
