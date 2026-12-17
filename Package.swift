// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SayLedgerCore",
    defaultLocalization: "zh-Hant",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)
    ],
    products: [
        .library(name: "SayLedgerCore", targets: ["SayLedgerCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", from: "0.59.1")
    ],
    targets: [
        .target(
            name: "SayLedgerCore",
            plugins: [.plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")]
        ),
        .testTarget(
            name: "SayLedgerCoreTests",
            dependencies: ["SayLedgerCore"]
        )
    ],
    swiftLanguageModes: [.v6]
)
