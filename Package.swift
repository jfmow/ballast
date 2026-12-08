// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ballast",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CWalk", cSettings: [.unsafeFlags(["-O2"])]),
        .target(name: "BallastCore", dependencies: ["CWalk"]),
        .executableTarget(name: "Ballast", dependencies: ["BallastCore"]),
        .testTarget(name: "BallastCoreTests", dependencies: ["BallastCore"]),
    ],
    swiftLanguageModes: [.v5]
)
