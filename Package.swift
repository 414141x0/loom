// swift-tools-version: 6.4

import PackageDescription

/// Swift 6 with strict memory safety. Nothing in this package says `unsafe`.
let safe: [SwiftSetting] = [
    .swiftLanguageMode(.v6), .strictMemorySafety(), .enableExperimentalFeature("Lifetimes"),
    .enableUpcomingFeature("InternalImportsByDefault"), .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]
/// What belongs to an interface runs on the main actor, unless it says something else.
let main = safe + [.defaultIsolation(MainActor.self)]

func font(_ names: String...) -> [Target.Dependency] { names.map { .product(name: $0, package: "swift-font") } }
/// Springs and curves as functions of time.
let timing: [Target.Dependency] = [.product(name: "Timing", package: "swift-ca")]
/// Pictures from files.
let codecs: [Target.Dependency] = [.product(name: "ImageCodecs", package: "swift-cg"), .product(name: "Film", package: "swift-media")]
/// Languages: order, numbers and dates.
let language: [Target.Dependency] = [.product(name: "LocaleKit", package: "swift-locale")]
/// Colours, curves, and maths for several numbers at once.
let color: [Target.Dependency] = [.product(name: "CurveKit", package: "swift-curves"), .product(name: "ColorKit", package: "swift-color"), .product(name: "SIMDKit", package: "swift-simd")]
let locks: [Target.Dependency] = [.product(name: "Sync", package: "swift-sync")]
let symbols: [Target.Dependency] = [.product(name: "VectorSymbols", package: "swift-symbols")]
let shaders: [Target.Dependency] = [.product(name: "Shaders", package: "swift-shaders"), .product(name: "ShaderDialect", package: "swift-shaders"), .product(name: "ShaderShapes", package: "swift-shaders")]
func gpu(_ names: String...) -> [Target.Dependency] { names.map { .product(name: $0, package: "swift-gpu") } }

let core: [Target.Dependency] = ["LoomFoundation", "LoomFlow", "LoomLayout", "LoomLight", "Loom"] + color + language
let all = core + ["LoomGPU", "LoomAgents", "LoomViews", "LoomCharts", "LoomDocuments", "LoomMedia"] + font("FontCore", "FontGraphics", "FontLayout", "FontSystem") + gpu("GPU", "GPUMetal")

let package = Package(
    name: "Loom",
    platforms: [.macOS("27.0"), .iOS("27.0"), .visionOS("27.0")],
    products: ["LoomFoundation", "LoomFlow", "LoomLayout", "LoomLight", "LoomSystem", "Loom", "LoomGPU", "LoomAgents", "LoomViews", "LoomCharts", "LoomDocuments", "LoomMedia", "LoomApple"].map {
        .library(name: $0, targets: [$0])
    } + [.executable(name: "loom", targets: ["LoomTool"])],
    dependencies: [
        .package(url: "https://github.com/414141x0/swift-ca.git", .upToNextMinor(from: "0.6.0")),
        .package(url: "https://github.com/414141x0/swift-cg.git", .upToNextMinor(from: "0.4.4")),
        .package(url: "https://github.com/414141x0/swift-color.git", .upToNextMinor(from: "0.4.0")),
        .package(url: "https://github.com/414141x0/swift-curves.git", .upToNextMinor(from: "0.4.0")),
        .package(url: "https://github.com/414141x0/swift-executors.git", .upToNextMinor(from: "0.2.2")),
        .package(url: "https://github.com/414141x0/swift-font.git", .upToNextMinor(from: "0.7.0")),
        .package(url: "https://github.com/414141x0/swift-gpu.git", .upToNextMinor(from: "0.8.0")),
        .package(url: "https://github.com/414141x0/swift-shaders.git", .upToNextMinor(from: "0.2.0")),
        .package(url: "https://github.com/414141x0/swift-locale.git", .upToNextMinor(from: "0.1.0")),
        .package(url: "https://github.com/414141x0/swift-media.git", .upToNextMinor(from: "0.11.2")),
        .package(url: "https://github.com/414141x0/swift-simd.git", .upToNextMinor(from: "0.6.0")),
        .package(url: "https://github.com/414141x0/swift-symbols.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/414141x0/swift-sync.git", .upToNextMinor(from: "0.2.1")),
    ],
    targets: [
        // Embedded Swift, which knows no platform. Each stands on those before it.
        .target(name: "LoomFoundation", swiftSettings: safe),
        .target(name: "LoomFlow", dependencies: ["LoomFoundation"], swiftSettings: safe),
        .target(name: "LoomLayout", dependencies: ["LoomFoundation"], swiftSettings: safe),
        .target(name: "LoomLight", dependencies: ["LoomFoundation"] + color, swiftSettings: safe),
        .target(
            name: "Loom",
            dependencies: ["LoomFoundation", "LoomFlow", "LoomLayout", "LoomLight"] + locks
                + font("FontCore", "FontShaper", "FontLayout", "FontGraphics", "FontDrawing")
                + symbols + color + timing + codecs + language,
            swiftSettings: safe),
        .target(name: "LoomGPU", dependencies: ["Loom", .product(name: "Film", package: "swift-media")] + gpu("GPU") + shaders, swiftSettings: safe),
        .target(name: "LoomAgents", dependencies: ["Loom", "LoomFlow"], swiftSettings: safe),
        .target(name: "LoomViews", dependencies: core + symbols, swiftSettings: main),
        .target(name: "LoomCharts", dependencies: core + ["LoomViews"] + font("FontLayout") + symbols, swiftSettings: main),
        .target(name: "LoomDocuments", dependencies: core + ["LoomViews"] + font("FontLayout") + symbols, swiftSettings: main),

        // The system, without Foundation. The header says how large everything is, so that Swift needs no pointers.
        .target(name: "CLoomSystem", linkerSettings: [.linkedFramework("AudioToolbox"), .linkedFramework("CoreAudio", .when(platforms: [.macOS]))]),
        .target(
            name: "LoomSystem", dependencies: ["CLoomSystem", "LoomFoundation"] + language + locks,
            swiftSettings: safe + [.enableExperimentalFeature("SafeInteropWrappers")]),
        .target(name: "LoomMedia", dependencies: core + locks + ["LoomViews", "LoomSystem", .product(name: "Executors", package: "swift-executors")] + font("FontLayout", "FontGraphics") + ["Film", "Sound", "Movies"].map { .product(name: $0, package: "swift-media") } + ["ImageCodecs", "Raster"].map { .product(name: $0, package: "swift-cg") } + symbols, swiftSettings: main),

        // The platform. What of it takes pointers is behind a few lines of Objective-C.
        .target(name: "CLoomKit", linkerSettings: [.linkedFramework("Carbon", .when(platforms: [.macOS]))]),
        .target(name: "LoomApple", dependencies: all + locks + ["LoomSystem", "CLoomKit"] + font("FontBuilding") + codecs, swiftSettings: main),
        .executableTarget(name: "LoomTool", dependencies: ["LoomSystem"], swiftSettings: safe),

        .target(name: "GalleryPages", dependencies: ["Loom", "LoomLight", "LoomViews", "LoomCharts", "LoomDocuments", "LoomMedia", "LoomSystem", "LoomFoundation"] + symbols + color + language, swiftSettings: main),
        .executableTarget(name: "Gallery", dependencies: ["GalleryPages", "LoomApple", "Loom", "LoomLight", "LoomViews"], swiftSettings: main),
        .executableTarget(name: "Notes", dependencies: ["LoomApple", "Loom", "LoomViews"], swiftSettings: main),
        .executableTarget(name: "LoomBench", dependencies: all + ["GalleryPages", "LoomApple", "CLoomSystem"] + codecs, swiftSettings: safe),
        .testTarget(name: "LoomTests", dependencies: all + locks + ["GalleryPages", "LoomApple", "LoomSystem"] + codecs + [.product(name: "Raster", package: "swift-cg"), .product(name: "Sound", package: "swift-media")], resources: [.copy("Files")], swiftSettings: safe),
    ]
)
