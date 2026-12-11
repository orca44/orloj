// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Orloj",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Orloj", path: "Sources/Orloj")
    ]
)
