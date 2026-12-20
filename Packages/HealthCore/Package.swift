// swift-tools-version: 5.9
// Algoritmos puros (sin HealthKit) para poder probarlos fuera del iPhone con `swift test`.
import PackageDescription

let package = Package(
    name: "HealthCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "HealthCore", targets: ["HealthCore"])],
    targets: [
        .target(name: "HealthCore"),
        .testTarget(name: "HealthCoreTests", dependencies: ["HealthCore"]),
    ]
)
