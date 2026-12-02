// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Shipwright",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "ShipwrightCore")],
    targets: [
        .executableTarget(
            name: "Shipwright",
            dependencies: [.product(name: "ShipwrightCore", package: "ShipwrightCore")],
            path: "App",
            exclude: ["Info.plist"]
        ),
        .executableTarget(
            name: "ShipwrightInstaller",
            path: "Installer",
            exclude: ["Info.plist"]
        ),
    ]
)
