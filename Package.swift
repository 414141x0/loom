// swift-tools-version: 6.4

import PackageDescription

let safe: [SwiftSetting] = [.enableExperimentalFeature("Lifetimes"), .swiftLanguageMode(.v6), .strictMemorySafety(), .enableUpcomingFeature("InternalImportsByDefault")]
func font(_ name: String) -> Target.Dependency { .product(name: name, package: "swift-font") }

let package = Package(
    name: "Loom",
    platforms: [.macOS("27.0"), .iOS("27.0"), .visionOS("27.0")],
    products: [
        .library(name: "Loom", targets: ["Loom"]),
        .library(name: "LoomFlow", targets: ["LoomFlow"]),
        .library(name: "LoomLayout", targets: ["LoomLayout"]),
        .library(name: "LoomLight", targets: ["LoomLight"]),
        .library(name: "LoomViews", targets: ["LoomViews"]),
        .library(name: "LoomGPU", targets: ["LoomGPU"]),
        .library(name: "LoomAgents", targets: ["LoomAgents"]),
        .library(name: "LoomApple", targets: ["LoomApple"]),
        .executable(name: "loom", targets: ["LoomTool"]),
    ],
    dependencies: [
        .package(url: "https://github.com/414141x0/swift-font.git", from: "0.1.0"),
        .package(url: "https://github.com/414141x0/swift-gpu.git", from: "0.2.0"),
    ],
    targets: [
        // Embedded Swift, without unsafe code. These don't know a platform.
        .target(name: "LoomFoundation", swiftSettings: safe),
        .target(name: "LoomFlow", dependencies: ["LoomFoundation"], swiftSettings: safe),
        .target(name: "LoomLayout", dependencies: ["LoomFoundation"], swiftSettings: safe),
        .target(name: "LoomLight", dependencies: ["LoomFoundation"], swiftSettings: safe),
        .target(name: "Loom", dependencies: ["LoomFoundation", "LoomFlow", "LoomLayout", "LoomLight", font("FontCore"), font("FontShaper"), font("FontLayout"), font("FontGraphics"), font("FontDrawing")], swiftSettings: safe),
        .target(name: "LoomGPU", dependencies: ["Loom", .product(name: "GPU", package: "swift-gpu")], swiftSettings: safe),
        .target(name: "LoomAgents", dependencies: ["Loom", "LoomFlow"], swiftSettings: safe),

        // Views with a body, state and bindings. They need a main actor, which Embedded Swift doesn't have, and no platform either.
        .target(name: "LoomViews", dependencies: ["LoomFoundation", "Loom", "LoomFlow", "LoomLayout", "LoomLight"], swiftSettings: safe + [.defaultIsolation(MainActor.self)]),

        // The platform.
        .target(name: "LoomApple", dependencies: ["Loom", "LoomViews", "LoomFlow", "LoomLayout", "LoomLight", "LoomGPU", "LoomAgents", font("FontSystem"), font("FontLayout"), font("FontGraphics"), font("FontCore"), .product(name: "GPUMetal", package: "swift-gpu"), .product(name: "GPU", package: "swift-gpu")], swiftSettings: safe + [.defaultIsolation(MainActor.self)]),
        .executableTarget(name: "LoomTool", swiftSettings: safe),
        .executableTarget(name: "Gallery", dependencies: ["LoomApple", "Loom", "LoomFlow"], swiftSettings: safe + [.defaultIsolation(MainActor.self)]),
        .executableTarget(name: "Notes", dependencies: ["LoomApple", "Loom", "LoomViews"], swiftSettings: safe + [.defaultIsolation(MainActor.self)]),
        .executableTarget(name: "LoomBench", dependencies: ["Loom", "LoomViews", "LoomFlow", "LoomLayout", "LoomLight", "LoomGPU", "LoomAgents", font("FontSystem"), font("FontLayout"), font("FontGraphics"), font("FontCore"), .product(name: "GPUMetal", package: "swift-gpu"), .product(name: "GPU", package: "swift-gpu")], swiftSettings: safe),
        .testTarget(name: "LoomTests", dependencies: ["LoomFoundation", "Loom", "LoomViews", "LoomFlow", "LoomLayout", "LoomLight", "LoomGPU", "LoomAgents", font("FontSystem"), font("FontLayout"), font("FontGraphics"), font("FontCore"), .product(name: "GPUMetal", package: "swift-gpu"), .product(name: "GPU", package: "swift-gpu")], swiftSettings: safe),
    ]
)
