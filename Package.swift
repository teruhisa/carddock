// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardDock",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CardDock", targets: ["CardImport"])],
    targets: [
        .target(name: "CardImportCore"),
        .executableTarget(name: "CardImport", dependencies: ["CardImportCore"]),
        .testTarget(name: "CardImportCoreTests", dependencies: ["CardImportCore"]),
    ],
    swiftLanguageModes: [.v5]
)
