// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ApertureKit",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "Catalog", targets: ["Catalog"]),
        .library(name: "Ingest", targets: ["Ingest"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
    ],
    targets: [
        .target(name: "Catalog", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "Ingest", dependencies: ["Catalog"]),
        .testTarget(name: "ApertureKitTests", dependencies: ["Catalog", "Ingest"]),
    ]
)
