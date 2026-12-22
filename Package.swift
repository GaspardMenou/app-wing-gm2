// swift-tools-version: 5.9
import PackageDescription

// xtool links the library's @main SwiftUI app into an iOS executable.
// The nested manifest belongs exclusively to Swift Playground.
let package = Package(
    name: "Wing",
    platforms: [.iOS(.v17)],
    products: [.library(name: "Wing", targets: ["AppModule"])],
    targets: [
        .target(
            name: "AppModule",
            path: "Wing.swiftpm",
            exclude: ["Package.swift", "Assets.xcassets"]
        )
    ]
)
