// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AccessibilityChecks",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AccessibilityChecks", targets: ["AccessibilityChecks"]),
        .executable(name: "accessibility-checks", targets: ["accessibility-checks"])
    ],
    targets: [
        .target(name: "AccessibilityChecks"),
        .executableTarget(name: "accessibility-checks", dependencies: ["AccessibilityChecks"]),
        .testTarget(name: "AccessibilityChecksTests", dependencies: ["AccessibilityChecks"])
    ]
)
