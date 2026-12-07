// swift-tools-version: 6.0
import PackageDescription

// PerchCore is Foundation only, so its tests also run on Linux (CI and cloud
// sessions). Everything that touches macOS (Accessibility, displays, hot keys,
// the app) lives in targets that only build on macOS.
var targets: [Target] = [
    // Config, display matching, frame math, shortcuts and the agent commands.
    // Talks to windows only through the WindowSystem protocol.
    .target(name: "PerchCore"),
    .testTarget(name: "PerchCoreTests", dependencies: ["PerchCore"]),
]

#if os(macOS)
targets += [
    // Accessibility, CoreGraphics displays and Carbon hot keys behind
    // PerchCore's protocols.
    .target(
        name: "PerchSystem",
        dependencies: ["PerchCore"],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [.linkedFramework("ApplicationServices"), .linkedFramework("Carbon"), .linkedFramework("AppKit")]
    ),
    .executableTarget(
        name: "Perch",
        dependencies: ["PerchCore", "PerchSystem", .product(name: "Sparkle", package: "Sparkle")],
        swiftSettings: [.swiftLanguageMode(.v5)],
        linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("SwiftUI"), .linkedFramework("ServiceManagement")]
    ),
]
#endif

let package = Package(
    name: "Perch",
    platforms: [.macOS(.v15)],
    // Sparkle (updates), used only by the macOS app target. Declared on every
    // platform so Package.resolved is the same wherever it is resolved
    // (Linux CI, Dependabot, a Mac).
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: targets
)
