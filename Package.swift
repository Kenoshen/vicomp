// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ViComp",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Auto-updates. The only part of the app that touches the network.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // Data model, SQLite storage and billing logic. No AppKit/SwiftUI, so
        // `swift test` covers it.
        .target(
            name: "ViCompCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // The app: windows, menus, PDF rendering, updater.
        .executableTarget(
            name: "ViComp",
            dependencies: [
                "ViCompCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ]
        ),
        .testTarget(
            name: "ViCompCoreTests",
            dependencies: ["ViCompCore"]
        ),
    ]
)
