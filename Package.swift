// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Lumigrab",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Lumigrab",
            path: "Sources/Lumigrab"
        )
    ]
)
