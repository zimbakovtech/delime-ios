// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DelimeCore",
    defaultLocalization: "en",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "DelimeCore", targets: ["DelimeCore"]),
    ],
    targets: [
        .target(name: "DelimeCore"),
        .testTarget(
            name: "DelimeCoreTests",
            dependencies: ["DelimeCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
