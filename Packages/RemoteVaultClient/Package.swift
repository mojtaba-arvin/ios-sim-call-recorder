// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RemoteVaultClient",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "RemoteVaultClient", targets: ["RemoteVaultClient"])],
    targets: [
        .target(name: "RemoteVaultClient"),
        .testTarget(name: "RemoteVaultClientTests", dependencies: ["RemoteVaultClient"])
    ]
)
