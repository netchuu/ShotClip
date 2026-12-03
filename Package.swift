// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ShotClip",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ShotClip",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
