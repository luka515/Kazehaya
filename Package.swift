// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kazehaya",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Kazehaya",
            targets: ["Kazehaya"]
        )
    ],
    targets: [
        .executableTarget(
            name: "Kazehaya",
            path: "Sources/Kazehaya"
        ),
        .testTarget(
            name: "KazehayaTests",
            dependencies: ["Kazehaya"],
            path: "Tests/KazehayaTests"
        )
    ]
)
