// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "AppVolume",
    platforms: [.macOS("14.2")],
    products: [
        .executable(name: "AppVolume", targets: ["AppVolume"]),
    ],
    targets: [
        .executableTarget(
            name: "AppVolume",
            path: "AppVolume",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "AppVolumeTests",
            dependencies: ["AppVolume"],
            path: "AppVolumeTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
