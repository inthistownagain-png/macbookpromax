// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "DockCore"),
    .testTarget(name: "DockCoreTests", dependencies: ["DockCore"]),
]
var products: [Product] = [.library(name: "DockCore", targets: ["DockCore"])]

// The interface needs AppKit, so it only builds on a Mac. DockCore and its tests build anywhere.
#if os(macOS)
targets.append(.executableTarget(name: "Berth", dependencies: ["DockCore"]))
products.append(.executable(name: "Berth", targets: ["Berth"]))
#endif

let package = Package(
    name: "Berth",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
