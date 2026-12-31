// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockFocus",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DockFocus", targets: ["DockFocus"])],
    targets: [
        .target(name: "FocusCore"),
        .executableTarget(name: "DockFocus", dependencies: ["FocusCore"]),
        .testTarget(name: "FocusCoreTests", dependencies: ["FocusCore"])
    ]
)
