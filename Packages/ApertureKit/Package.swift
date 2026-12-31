// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ApertureKit",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "Catalog", targets: ["Catalog"]),
        .library(name: "Ingest", targets: ["Ingest"]),
        .library(name: "ApertureReader", targets: ["ApertureReader"]),
        .library(name: "Rendering", targets: ["Rendering"]),
        .library(name: "Companion", targets: ["Companion"]),
        .library(name: "Browse", targets: ["Browse"]),
        .executable(name: "aplib", targets: ["aplib"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
    ],
    targets: [
        .target(name: "Catalog", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "Ingest", dependencies: ["Catalog"]),
        .target(name: "ApertureReader", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "Rendering"),
        .target(name: "Browse"),
        .target(name: "Companion", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "aplib", dependencies: ["ApertureReader"]),
        .testTarget(name: "ApertureKitTests",
                    dependencies: ["Catalog", "Ingest", "ApertureReader", "Rendering", "Companion", "Browse",
                                   .product(name: "GRDB", package: "GRDB.swift")]),
    ]
)
