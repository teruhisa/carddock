// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardImport",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CardImport", targets: ["CardImport"])],
    targets: [
        .target(name: "CardImportCore"),
        .executableTarget(name: "CardImport", dependencies: ["CardImportCore"]),
        .testTarget(name: "CardImportCoreTests", dependencies: ["CardImportCore"]),
    ],
    swiftLanguageModes: [.v5]
)
