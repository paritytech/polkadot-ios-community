// swift-tools-version: 5.11
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "HydrationSdk",
    platforms: [.iOS(.v17)],
    products: [
        .library(
            name: "HydrationSdk",
            targets: ["HydrationSdk"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/novasamatech/substrate-sdk-ios",
            from: "5.7.0"
        ),
        .package(
            url: "https://github.com/attaswift/BigInt",
            from: "5.5.1"
        ),
        .package(
            url: "https://github.com/novasamatech/extrinsic-service-ios",
            from: "1.11.0"
        ),
        .package(path: "../ChainStore"),
        .package(path: "../CommonService"),
        .package(path: "../SubstrateOperation")
    ],
    targets: [
        .target(
            name: "HydrationSdk",
            dependencies: [
                .product(name: "BigInt", package: "BigInt"),
                .product(name: "SubstrateSdk", package: "substrate-sdk-ios"),
                .product(name: "SubstrateStorageSubscription", package: "substrate-sdk-ios"),
                .product(name: "SubstrateStateCall", package: "substrate-sdk-ios"),
                .product(name: "ExtrinsicService", package: "extrinsic-service-ios"),
                .product(name: "ChainStore", package: "ChainStore"),
                .product(name: "CommonService", package: "CommonService"),
                .product(name: "SubstrateOperation", package: "SubstrateOperation")
            ]
        )
    ]
)
