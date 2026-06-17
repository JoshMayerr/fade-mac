// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Fade",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Fade", targets: ["Fade"]),
        .executable(name: "fade-hosts-helper", targets: ["FadeHostsHelper"])
    ],
    targets: [
        .executableTarget(
            name: "Fade",
            path: "Sources/Fade",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "FadeHostsHelper",
            path: "Sources/FadeHostsHelper"
        )
    ]
)
