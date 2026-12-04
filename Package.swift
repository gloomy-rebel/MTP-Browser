// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MTP-Browser",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MTPKit", targets: ["MTPKit"]),
        .executable(name: "mtp", targets: ["mtp"]),
        .executable(name: "MTPBrowser", targets: ["MTPBrowser"]),
    ],
    targets: [
        .target(
            name: "MTPKit",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("IOUSBHost"),
            ]
        ),
        .executableTarget(name: "mtp", dependencies: ["MTPKit"]),
        .executableTarget(
            name: "MTPBrowser", dependencies: ["MTPKit"],
            resources: [.copy("Resources/logo.svg")]
        ),
        .testTarget(name: "MTPKitTests", dependencies: ["MTPKit"]),
    ]
)
