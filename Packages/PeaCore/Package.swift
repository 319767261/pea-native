// swift-tools-version: 6.0
import PackageDescription

// 纯逻辑层：只依赖 Foundation，因此可以在 Linux 上用 `swift test` 直接跑，
// 不依赖 iOS SDK；SwiftUI 层在 Pea 工程里单独编译。
let package = Package(
    name: "PeaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PeaCore", targets: ["PeaCore"])
    ],
    targets: [
        .target(
            name: "PeaCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "PeaCoreTests",
            dependencies: ["PeaCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
