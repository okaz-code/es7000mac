// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ES7000HScan",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ScanKit"),
        .executableTarget(name: "ES7000HScan", dependencies: ["ScanKit"]),
        .executableTarget(name: "SmokeTest", dependencies: ["ScanKit"]),
    ]
)
