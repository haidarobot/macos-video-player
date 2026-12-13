// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "VideoPlayer",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "VideoPlayer",
            path: "Sources/VideoPlayer",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
