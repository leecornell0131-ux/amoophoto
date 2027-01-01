// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TidyKit",
    platforms: [.iOS("18.0"), .macOS("14.0")],
    products: [.library(name: "TidyKit", targets: ["TidyKit"])],
    targets: [
        .target(name: "TidyKit", resources: [.process("Resources")]),
        .testTarget(name: "TidyKitTests", dependencies: ["TidyKit"], resources: [.copy("Fixtures")]),
    ]
)
