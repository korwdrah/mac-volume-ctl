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
            dependencies: ["GainStateC"],
            path: "AppVolume",
            exclude: ["Info.plist", "Audio/GainState.c", "Audio/GainState.h"]
        ),
        .target(
            name: "GainStateC",
            path: "AppVolume/Audio",
            sources: ["GainState.c"],
            publicHeadersPath: "."
        ),
        .testTarget(
            name: "AppVolumeTests",
            dependencies: ["AppVolume", "GainStateC"],
            path: "AppVolumeTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
