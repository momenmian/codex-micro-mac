// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CodexMicroPanel",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Test-only: the CLT toolchain doesn't bundle the Testing module (Xcode does).
        .package(url: "https://github.com/swiftlang/swift-testing", from: "6.3.0"),
    ],
    targets: [
        .executableTarget(
            name: "CodexMicroPanel",
            path: "CodexMicroPanel"
        ),
        .testTarget(
            name: "CodexMicroPanelTests",
            dependencies: [
                "CodexMicroPanel",
                .product(name: "Testing", package: "swift-testing"),
            ],
            path: "Tests",
            resources: [.copy("CodexBridgeTests/Fixtures")]
        ),
    ]
)
