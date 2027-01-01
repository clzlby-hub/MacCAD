// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacCAD",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacCAD", targets: ["MacCAD"])
    ],
    targets: [
        .executableTarget(
            name: "MacCAD",
            path: "Sources/MacCAD",
            linkerSettings: [
                .linkedLibrary("z")
            ]
        )
    ]
)
