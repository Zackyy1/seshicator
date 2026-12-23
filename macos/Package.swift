// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Seshicator",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Seshicator", targets: ["Seshicator"]),
        .executable(name: "seshicator-hook", targets: ["seshicator-hook"]),
    ],
    targets: [
        // Pure logic: parsing, state reduction, formatting. No AppKit.
        .target(name: "SeshicatorCore"),
        // SwiftUI views + AppKit panel + services. A library so Xcode previews work.
        .target(
            name: "SeshicatorKit",
            dependencies: ["SeshicatorCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Seshicator",
            dependencies: ["SeshicatorKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Tiny CLI invoked by Claude Code hooks + statusline; forwards events to the app.
        .executableTarget(name: "seshicator-hook", dependencies: ["SeshicatorCore"]),
        .testTarget(name: "SeshicatorCoreTests", dependencies: ["SeshicatorCore"]),
    ]
)
