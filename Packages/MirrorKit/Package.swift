// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MirrorKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MirrorCore", targets: ["MirrorCore"]),
        .library(name: "MirrorApple", targets: ["MirrorApple"]),
    ],
    targets: [
        // Pure Foundation + POSIX. No Apple-only frameworks, so protocol code is unit-testable anywhere.
        .target(name: "MirrorCore"),
        // VideoToolbox / AVFoundation / CoreMediaIO / AppKit glue. macOS only.
        .target(name: "MirrorApple", dependencies: ["MirrorCore"]),
        .testTarget(name: "MirrorCoreTests", dependencies: ["MirrorCore"]),
    ]
)
