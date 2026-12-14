// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GhifMobileClient",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "GhifMobileClient", targets: ["GhifMobileClient"])
    ],
    targets: [
        .target(name: "GhifMobileClient"),
        .testTarget(
            name: "GhifMobileClientTests",
            dependencies: ["GhifMobileClient"],
            resources: [.process("Fixtures")]
        )
    ]
)
