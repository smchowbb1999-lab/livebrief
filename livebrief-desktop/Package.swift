// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "LiveBriefDesktop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "LiveBriefDesktop", targets: ["LiveBriefDesktop"])
    ],
    targets: [
        .executableTarget(
            name: "LiveBriefDesktop",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Security")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
