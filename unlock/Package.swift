// swift-tools-version: 5.9
import PackageDescription

// LatchCore is plain Swift and builds anywhere. The Mac targets need macOS 14.
var targets: [Target] = [
    .target(name: "LatchCore"),
    .testTarget(name: "LatchCoreTests", dependencies: ["LatchCore"]),
]
var products: [Product] = [.library(name: "LatchCore", targets: ["LatchCore"])]

#if os(macOS)
targets += [
    .target(name: "LatchMac", dependencies: ["LatchCore"]),
    .executableTarget(name: "FaceLatch", dependencies: ["LatchMac"]),
    .testTarget(name: "LatchMacTests", dependencies: ["LatchMac"], exclude: ["Golden"]),
]
products.append(.executable(name: "FaceLatch", targets: ["FaceLatch"]))
#endif

let package = Package(
    name: "FaceLatch",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
