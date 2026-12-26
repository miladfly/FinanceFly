// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FinanceFly",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        // xtool: exactly one library product = the app
        .library(
            name: "FinanceFly",
            targets: ["FinanceFly"]
        ),
    ],
    targets: [
        .target(
            name: "FinanceFly"
        ),
    ],
    swiftLanguageModes: [.v5]
)
