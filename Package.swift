// swift-tools-version: 6.0
import PackageDescription

// PanelerCore is Foundation only, so its tests also run on Linux (CI and cloud
// sessions). Everything that touches macOS (Accessibility, displays, hot keys,
// the app) lives in targets that only build on macOS.
var targets: [Target] = [
    // Config, display matching, frame math, shortcuts and the agent commands.
    // Talks to windows only through the WindowSystem protocol.
    .target(name: "PanelerCore"),
    .testTarget(name: "PanelerCoreTests", dependencies: ["PanelerCore"]),
]

#if os(macOS)
targets += [
    // Accessibility, CoreGraphics displays and Carbon hot keys behind
    // PanelerCore's protocols.
    .target(
        name: "PanelerSystem",
        dependencies: ["PanelerCore"],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [.linkedFramework("ApplicationServices"), .linkedFramework("Carbon"), .linkedFramework("AppKit")]
    ),
    .executableTarget(
        name: "Paneler",
        dependencies: ["PanelerCore", "PanelerSystem", .product(name: "Sparkle", package: "Sparkle")],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("SwiftUI"), .linkedFramework("ServiceManagement")]
    ),
]
#endif

let package = Package(
    name: "Paneler",
    platforms: [.macOS(.v15)],
    // Sparkle (updates), used only by the macOS app target. Declared on every
    // platform so Package.resolved is the same wherever it is resolved
    // (Linux CI, Dependabot, a Mac).
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: targets
)
