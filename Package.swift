// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HandTrackCursor",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "GestureCore"),
        .executableTarget(name: "HandTuner", dependencies: ["GestureCore"]),
        .testTarget(name: "GestureCoreTests", dependencies: ["GestureCore"]),
    ]
)
