// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KiteWatchCore",
    platforms: [.watchOS(.v10), .macOS(.v13), .iOS(.v16)],
    products: [.library(name: "KiteWatchCore", targets: ["KiteWatchCore"])],
    targets: [
        .target(name: "KiteWatchCore"),
        .testTarget(name: "KiteWatchCoreTests", dependencies: ["KiteWatchCore"]),
    ]
)
