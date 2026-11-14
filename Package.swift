
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SoXNKCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "TradeCore", targets: ["TradeCore"])],
    targets: [
        .target(name: "TradeCore"),
        .testTarget(name: "TradeCoreTests", dependencies: ["TradeCore"])
    ]
)
