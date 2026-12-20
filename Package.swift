// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Claudicator",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Claudicator", targets: ["Claudicator"]),
        .executable(name: "claudicator-hook", targets: ["claudicator-hook"]),
    ],
    targets: [
        // Pure logic: parsing, state reduction, formatting. No AppKit.
        .target(name: "ClaudicatorCore"),
        // SwiftUI views + AppKit panel + services. A library so Xcode previews work.
        .target(
            name: "ClaudicatorKit",
            dependencies: ["ClaudicatorCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Claudicator",
            dependencies: ["ClaudicatorKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Tiny CLI invoked by Claude Code hooks + statusline; forwards events to the app.
        .executableTarget(name: "claudicator-hook", dependencies: ["ClaudicatorCore"]),
        .testTarget(name: "ClaudicatorCoreTests", dependencies: ["ClaudicatorCore"]),
    ]
)
