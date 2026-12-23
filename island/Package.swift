// swift-tools-version:5.9
import PackageDescription

// IslandCore is plain Foundation code, so it builds and tests anywhere.
// The app itself needs AppKit and SwiftUI and is only added on a Mac.
var products: [Product] = [.library(name: "IslandCore", targets: ["IslandCore"])]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "IslandCore"),
    .testTarget(name: "IslandCoreTests", dependencies: ["IslandCore"]),
]

#if os(macOS)
products.append(.executable(name: "Islet", targets: ["Islet"]))
dependencies.append(.package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.5.1"))
targets.append(.executableTarget(
    name: "Islet",
    dependencies: ["IslandCore", .product(name: "SwiftTerm", package: "SwiftTerm")]
))
#endif

let package = Package(
    name: "Islet",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets,
    swiftLanguageVersions: [.v5]
)
