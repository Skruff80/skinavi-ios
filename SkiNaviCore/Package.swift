// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SkiNaviCore",
    defaultLocalization: "de",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SkiNaviCore", targets: ["SkiNaviCore"])
    ],
    targets: [
        .target(name: "SkiNaviCore"),
        .testTarget(
            name: "SkiNaviCoreTests",
            dependencies: ["SkiNaviCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
