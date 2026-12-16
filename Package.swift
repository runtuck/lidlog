// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lidlog",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LidlogCore", targets: ["LidlogCore"]),
        .executable(name: "LidlogApp", targets: ["LidlogApp"]),
        .executable(name: "lidlog", targets: ["lidlog"]),
    ],
    targets: [
        .target(
            name: "LidlogCore",
            resources: [.copy("Resources/ReasonCatalog.json")],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(name: "LidlogApp", dependencies: ["LidlogCore"]),
        .executableTarget(name: "lidlog", dependencies: ["LidlogCore"]),
        .testTarget(
            name: "LidlogCoreTests",
            dependencies: ["LidlogCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
