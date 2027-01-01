// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FaceKit",
    platforms: [.iOS("18.0"), .macOS("14.0")],
    products: [.library(name: "FaceKit", targets: ["FaceKit"])],
    targets: [
        .target(name: "FaceKit"),
        .testTarget(name: "FaceKitTests", dependencies: ["FaceKit"], resources: [.copy("Fixtures")]),
    ]
)
