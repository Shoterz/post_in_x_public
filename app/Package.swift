// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PostInX",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PostInX", targets: ["PostInX"]),
    ],
    targets: [
        .executableTarget(
            name: "PostInX",
            path: "Sources/PostInX"
        ),
    ]
)
