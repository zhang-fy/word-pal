// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WordPal",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WordKit", targets: ["WordKit"]),
        .executable(name: "WordPal", targets: ["WordPal"]),
    ],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs", from: "6.0.0"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/soffes/HotKey", from: "0.2.0"),
    ],
    targets: [
        .target(name: "WordKit", dependencies: [
            .product(name: "FSRS", package: "swift-fsrs"),
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
        .executableTarget(name: "WordPal", dependencies: [
            "WordKit",
            .product(name: "HotKey", package: "HotKey"),
        ]),
        .testTarget(name: "WordKitTests", dependencies: ["WordKit"]),
        // T8 存词 harness：桩 + 符号链接真源 CaptureViewModel，跑原 30 断言
        .testTarget(name: "CaptureHarnessTests", dependencies: ["WordKit"]),
    ]
)
