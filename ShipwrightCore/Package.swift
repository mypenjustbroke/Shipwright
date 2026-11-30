// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ShipwrightCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "ShipwrightCore", targets: ["ShipwrightCore"])],
    targets: [
        .target(name: "ShipwrightCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "ShipwrightCoreTests", dependencies: ["ShipwrightCore"]),
    ]
)
