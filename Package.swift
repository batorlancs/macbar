// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "macbar",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "macbar",
            path: "Sources/macbar",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
