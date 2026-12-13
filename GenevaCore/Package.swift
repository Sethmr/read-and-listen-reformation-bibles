// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GenevaCore",
    platforms: [.iOS(.v17), .macOS(.v15), .tvOS("26.0"), .visionOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "GenevaCore", targets: ["GenevaCore"])
    ],
    targets: [
        .target(name: "GenevaCore"),
        .testTarget(
            name: "GenevaCoreTests",
            dependencies: ["GenevaCore"],
            resources: [.copy("Fixture")]
        )
    ],
    swiftLanguageModes: [.v6]
)
