// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "AppStores",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "AppStoresKit", targets: ["AppStoresKit"]),
        .executable(name: "appstores", targets: ["appstores"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/apple/swift-configuration", from: "1.5.0"),
        .package(url: "https://github.com/apple/swift-system", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-crypto", from: "5.1.1"),
        .package(url: "https://github.com/velocityzen/fp-swift", from: "4.8.0"),
        .package(url: "https://github.com/velocityzen/fp-swift-service", from: "0.2.1"),
        .package(url: "https://github.com/velocityzen/OperatingSystemCommands", from: "0.5.0"),
        .package(url: "https://github.com/velocityzen/hegel-swift", from: "0.53.0"),
    ],
    targets: [
        // zlib, which both macOS and Linux have: Apple's reports come gzipped.
        .systemLibrary(
            name: "CZlib",
            providers: [.apt(["zlib1g-dev"])]
        ),
        .target(
            name: "AppStoresKit",
            dependencies: [
                "CZlib",
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPRetry", package: "fp-swift"),
                // ES256 signatures for API tokens: CryptoKit on Apple platforms.
                .product(
                    name: "Crypto",
                    package: "swift-crypto",
                    condition: .when(platforms: [.linux])
                ),
            ],
            swiftSettings: callerIsolation
        ),
        .executableTarget(
            name: "appstores",
            dependencies: [
                "AppStoresKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "SystemPackage", package: "swift-system"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "ProcessSignals", package: "fp-swift-service"),
                .product(name: "OperatingSystemCommands", package: "OperatingSystemCommands"),
            ],
            swiftSettings: callerIsolation
        ),
        .testTarget(
            name: "AppStoresKitTests",
            dependencies: [
                "AppStoresKit",
                .product(
                    name: "Crypto",
                    package: "swift-crypto",
                    condition: .when(platforms: [.linux])
                ),
                .product(name: "FPRetry", package: "fp-swift"),
            ],
            swiftSettings: callerIsolation
        ),
        .testTarget(
            name: "appstoresTests",
            dependencies: [
                "appstores",
                "AppStoresKit",
                .product(
                    name: "Crypto",
                    package: "swift-crypto",
                    condition: .when(platforms: [.linux])
                ),
                .product(name: "Configuration", package: "swift-configuration"),
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            swiftSettings: callerIsolation
        ),
        // Property tests with Hegel. Its engine runs on macOS and Linux, as appstores does.
        .testTarget(
            name: "AppStoresKitPropertyTests",
            dependencies: [
                "AppStoresKit",
                "CZlib",
                .product(
                    name: "Crypto",
                    package: "swift-crypto",
                    condition: .when(platforms: [.linux])
                ),
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            swiftSettings: callerIsolation
        ),
    ]
)

// Async functions and closures run on the caller's actor.
var callerIsolation: [SwiftSetting] { [.enableUpcomingFeature("NonisolatedNonsendingByDefault")] }
