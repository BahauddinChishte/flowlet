// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Flowlet",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Flowlet", targets: ["Flowlet"])
    ],
    targets: [
        // Pure timer logic: no UI, fully unit-tested.
        .target(name: "FlowletCore"),
        // The macOS app: menu bar item, floating block, settings.
        .executableTarget(name: "Flowlet", dependencies: ["FlowletCore"]),
        .testTarget(name: "FlowletCoreTests", dependencies: ["FlowletCore"]),
    ]
)
