// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "BackyardBirds",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    dependencies: [.package(name: "Loom", path: "../..")],
    targets: [
        .executableTarget(
            name: "BackyardBirds",
            dependencies: ["Loom", "LoomFoundation", "LoomSystem", "LoomViews", "LoomApple"].map { .product(name: $0, package: "Loom") },
            resources: [.copy("Art")],
            swiftSettings: [.swiftLanguageMode(.v6), .strictMemorySafety(), .defaultIsolation(MainActor.self), .enableUpcomingFeature("NonisolatedNonsendingByDefault")])
    ]
)
