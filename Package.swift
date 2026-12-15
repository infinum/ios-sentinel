// swift-tools-version:5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Sentinel",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "Sentinel",
            targets: ["Sentinel"]
        ),
        .library(
            name: "SentinelPulse",
            targets: ["SentinelPulse"]
        ),
        .library(
            name: "SentinelMacConnection",
            targets: ["SentinelMacConnection"]
        ),
        // Only the Sentinel Companion app links it.
        .library(
            name: "SentinelCompanionKit",
            targets: ["SentinelCompanionKit"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/kean/Pulse.git", "4.0.0"..<"6.0.0")
    ],
    targets: [
        .target(
            name: "Sentinel",
            dependencies: [],
            path: "Sentinel",
            resources: [
                .process("Assets"),
                .copy("SupportingFiles/PrivacyInfo.xcprivacy")
            ]
        ),
        .target(
            name: "SentinelPulse",
            dependencies: [
                "Sentinel",
                // Pulse has no embeddable console on macOS, so the tool is iOS-only.
                .product(name: "Pulse", package: "Pulse", condition: .when(platforms: [.iOS])),
                .product(name: "PulseUI", package: "Pulse", condition: .when(platforms: [.iOS]))
            ],
            path: "SentinelPulse"
        ),
        // What the device and the Mac both speak. Not a product: it reaches apps through the two below.
        .target(
            name: "SentinelRemote",
            dependencies: ["Sentinel"],
            path: "SentinelRemote"
        ),
        .target(
            name: "SentinelMacConnection",
            dependencies: ["Sentinel", "SentinelRemote"],
            path: "SentinelMacConnection"
        ),
        .target(
            name: "SentinelCompanionKit",
            dependencies: ["Sentinel", "SentinelRemote"],
            path: "SentinelCompanionKit"
        ),
        .testTarget(
            name: "SentinelTests",
            dependencies: ["Sentinel"],
            path: "Tests/SentinelTests"
        ),
        .testTarget(
            name: "SentinelPulseTests",
            dependencies: ["SentinelPulse"],
            path: "Tests/SentinelPulseTests"
        ),
        // One target for both sides, as several suites run a device and a Mac against each other.
        .testTarget(
            name: "SentinelCompanionTests",
            dependencies: ["SentinelRemote", "SentinelMacConnection", "SentinelCompanionKit"],
            path: "Tests/SentinelCompanionTests"
        )
    ]
)
