// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AmbreKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "AmbreKit", targets: ["AmbreKit"]),
        .library(name: "AmbreWidgetViews", targets: ["AmbreWidgetViews"]),
    ],
    targets: [
        .target(name: "AmbreKit"),
        .target(name: "AmbreWidgetViews", dependencies: ["AmbreKit"]),
        .executableTarget(name: "ambre-hook", dependencies: ["AmbreKit"]),
        // Le hook est une dépendance pour que `swift test` le construise à côté du bundle de tests.
        .testTarget(name: "AmbreKitTests", dependencies: ["AmbreKit", "ambre-hook"]),
    ]
)
