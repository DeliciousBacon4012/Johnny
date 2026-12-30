// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Johnny",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Johnny"),
        .testTarget(name: "JohnnyTests", dependencies: ["Johnny"]),
    ]
)
