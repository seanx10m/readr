// swift-tools-version: 6.0
import PackageDescription

// Readr is one menu-bar app made of independent features. Each feature is its own
// library target so the features compile (and break) in isolation, and anything they
// share lives in ReadrKit. The executable only wires features into the menu bar,
// the Settings window and the readr:// URL scheme.
//
// Swift 5 language mode: AppKit, Carbon and AVFoundation callbacks are main-thread by
// contract but not annotated for Swift 6 strict concurrency.
let swift5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Readr",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Readr", targets: ["Readr"]),
    ],
    targets: [
        .target(name: "ReadrKit", swiftSettings: swift5),
        .target(name: "ReadrSpeak", dependencies: ["ReadrKit"], swiftSettings: swift5),
        .target(name: "ReadrPacer", dependencies: ["ReadrKit"], swiftSettings: swift5),
        .executableTarget(
            name: "Readr",
            dependencies: ["ReadrKit", "ReadrSpeak", "ReadrPacer"],
            swiftSettings: swift5
        ),
        .testTarget(name: "ReadrKitTests", dependencies: ["ReadrKit"], swiftSettings: swift5),
        .testTarget(name: "ReadrSpeakTests", dependencies: ["ReadrSpeak"], swiftSettings: swift5),
        .testTarget(name: "ReadrPacerTests", dependencies: ["ReadrPacer"], swiftSettings: swift5),
    ]
)
