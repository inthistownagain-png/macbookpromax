// swift-tools-version:5.9
import PackageDescription

// PadCore and CMultitouch build on any platform, so the logic can be tested
// without a Mac. The app itself needs AppKit and is only declared on macOS.
var targets: [Target] = [
    .target(name: "CMultitouch"),
    .target(name: "PadCore"),
    .testTarget(name: "PadCoreTests", dependencies: ["PadCore", "CMultitouch"]),
]
var products: [Product] = [.library(name: "PadCore", targets: ["PadCore"])]

#if os(macOS)
targets.append(.executableTarget(name: "Padwork", dependencies: ["PadCore", "CMultitouch"]))
targets.append(.testTarget(name: "PadworkTests", dependencies: ["Padwork", "PadCore"]))
products.append(.executable(name: "Padwork", targets: ["Padwork"]))
#endif

let package = Package(
    name: "Padwork",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
